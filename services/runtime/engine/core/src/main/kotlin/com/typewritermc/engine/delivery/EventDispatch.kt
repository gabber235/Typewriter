package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.isOf
import com.typewritermc.engine.events.workSubjects
import com.typewritermc.engine.evidence.OccurrenceEvidence
import com.typewritermc.engine.session.Holds
import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.events.Recipient
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.event.ClaimedSession
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.DeliveredContent
import skirout.editor.v1.event.DeliveryRefusal
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventAvailability
import skirout.editor.v1.event.EventDelivery
import java.time.Clock
import java.time.Instant
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration
import kotlin.time.toKotlinDuration
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/**
 * How long a delivery tries. One request waits [request] for its answer, or that much longer than the [poll] it asks a
 * running event's engine to wait. A lost request is sent again after [backoff], twice as long each time up to
 * [backoffMost]. Nothing is sent once [within] passed.
 */
data class DeliveryTimings(
    val request: Duration = 5.seconds,
    val poll: Duration = 10.seconds,
    val backoff: Duration = 100.milliseconds,
    val backoffMost: Duration = 2.seconds,
    val within: Duration = 30.seconds,
)

/** One event to send, with everything that stays the same for all its destinations and retries. */
internal data class Sending(
    val event: Event,
    val subject: Identity,
    val to: SendTo,
    val origin: Origin?,
    val publication: String?,
    val occurrence: OccurrenceEvidence,
    val deadline: Instant,
    /**
     * The sessions this engine held when it ran the event itself, none when it did not. The event reached them, so only
     * other sessions on other engines are still to get it: one of these that moves takes the event nowhere.
     */
    val ranFor: Set<Session>,
    /**
     * The connections the rule that sends it runs for, as far as the event is about them. Once one is gone the event goes
     * nowhere, so a rule that waited never reaches the connection that replaced it.
     */
    val within: Map<Session, String> = emptyMap(),
    /** Who caused the event the chain began with, see [Lineage.causedBy]. */
    val causedBy: PrincipalId?,
    /** What a chain brings along when [event] is its next step, null for an event by itself. A step runs on one engine only. */
    val arriving: Arriving? = null,
) {
    val action: Boolean get() = occurrence.id.source == OccurrenceSource.RealmHost
    val ranHere: Boolean get() = ranFor.isNotEmpty()
}

/**
 * Sends events to the engines holding their subject. The recipients are chosen once, from one revision of who holds
 * what, and are never added to. Each gets the event at most once: a request is repeated only to the same run of the
 * engine, which joins it to the first. When an answer was lost and that run is gone, the outcome is unknown.
 *
 * A send is work of its subject in the host from its start to its result, also while it waits. Once the deployment is
 * [stopping] no engine is tried any more, here or elsewhere; only an event an engine already runs is still waited for.
 *
 * Events about one subject are admitted by each engine in the order they were sent here; other subjects do not wait.
 *
 * Built once by [EngineDelivery] from what the deployment provides: each parameter is one collaborator.
 */
@Suppress("LongParameterList")
internal class EventDispatch(
    private val activation: EngineActivation,
    private val here: EngineId,
    private val codec: StoredCodec,
    private val graph: EngineGraph,
    private val admission: Admission,
    private val wire: EventWire,
    scope: CoroutineScope,
    private val work: WorkSource,
    private val timings: DeliveryTimings,
    private val clock: Clock,
    private val stopping: StateFlow<Boolean>,
) {
    private val lanes = Lanes()
    private val steps = StepCodec(codec)

    /** One send that fails ends alone. */
    private val sends = CoroutineScope(scope.coroutineContext + SupervisorJob(scope.coroutineContext[Job]))

    fun send(sending: Sending): Deferred<SendResult> {
        val lane = (sending.subject as? Session)?.protagonist ?: sending.subject
        val item = work.begin("send ${sending.event::class.simpleName}", sending.subject.workSubjects)
        val turns = ConcurrentLinkedQueue<Lanes.Turn>()
        val choosing = lanes.enter(lane).also(turns::add)

        fun enter(to: Target) {
            to.turn = lanes.enter(lane to to.engine).also(turns::add)
        }
        val sent =
            sends.async {
                if (!sending.ranHere) sending.occurrence.record(EvidenceStep.Sent)
                choosing.await()
                val chosen = choose(sending)
                // An engine's turn starts before the subject's ends, so two events reach it in the order they were sent.
                if (chosen is Chosen.Targets) {
                    chosen.targets.take(if (sending.arriving == null) chosen.targets.size else 1).forEach(::enter)
                }
                choosing.leave()
                val result =
                    when (chosen) {
                        is Chosen.Result -> chosen.result
                        is Chosen.Targets -> SendResult.Answered(sending.toAllOrOne(chosen.targets, ::enter))
                    }
                // Finding no other holder adds nothing when this engine ran it already.
                if (!sending.ranHere || result is SendResult.Answered) sending.occurrence.answered(result)
                result
            }
        // Also when it was cancelled before it started, which runs none of the above.
        sent.invokeOnCompletion {
            turns.forEach(Lanes.Turn::leave)
            item.end()
        }
        return sent
    }

    /** Whether [send] would find an engine that runs [sending] now. Takes no turn, as nothing is sent. */
    suspend fun check(sending: Sending): EventAvailability =
        when (val chosen = choose(sending)) {
            is Chosen.Result -> chosen.result.toAvailability()
            is Chosen.Targets -> check(sending, chosen.targets)
        }

    private suspend fun check(
        sending: Sending,
        targets: List<Target>,
    ): EventAvailability =
        coroutineScope {
            val encoded = lazy { contentOf(sending) }
            val answers =
                targets
                    .map { to ->
                        async {
                            if (to.engine == here) {
                                admission.check(sending.deliveryTo(to, targets))
                            } else {
                                Remote(sending, to, targets, encoded).check()
                            }
                        }
                    }.awaitAll()
            answers.firstOrNull { it == EventAvailability.AVAILABLE } ?: answers.first()
        }

    /**
     * An event goes to all [targets]. A step of a chain has its effect once, so it goes to the first of them, and to the
     * next only when that one is sure that nothing ran there, as the panel is for an entry of the game. The next one's turn
     * is taken only then, so a slow step holds up nothing on an engine that may never get it.
     */
    private suspend fun Sending.toAllOrOne(
        targets: List<Target>,
        enter: (Target) -> Unit,
    ): Map<Recipient, Delivered> {
        if (arriving == null) return deliver(this, targets)
        val outcomes = linkedMapOf<Recipient, Delivered>()
        for ((index, target) in targets.withIndex()) {
            if (index > 0) enter(target)
            outcomes += deliver(this, listOf(target))
            if (outcomes.values.last() != Delivered.NotHandled) break
        }
        return outcomes
    }

    private fun contentOf(sending: Sending): DeliveredContent =
        when (val arriving = sending.arriving) {
            null -> DeliveredContent.EventWrapper(codec.encode(sending.event))
            else -> DeliveredContent.StepWrapper(steps.encode(sending.event as TriggeredEvent<*>, arriving))
        }

    private suspend fun deliver(
        sending: Sending,
        targets: List<Target>,
    ): Map<Recipient, Delivered> =
        coroutineScope {
            val encoded = lazy { contentOf(sending) }
            targets
                .map { to ->
                    async {
                        try {
                            to.turn.await()
                            val outcome =
                                if (to.engine ==
                                    here
                                ) {
                                    runHere(sending, to, targets)
                                } else {
                                    Remote(sending, to, targets, encoded).deliver()
                                }
                            Recipient(to.engine, to.claims.keys) to outcome
                        } finally {
                            to.turn.leave()
                        }
                    }
                }.awaitAll()
                .toMap()
        }

    private suspend fun runHere(
        sending: Sending,
        to: Target,
        targets: List<Target>,
    ): Delivered {
        val running = admission.admit(sending.deliveryTo(to, targets))
        to.turn.leave()
        // Read directly when it is known, as a wait of no time would lose it.
        if (running.isCompleted) return running.await()
        return before(sending.deadline) { running.await() } ?: Delivered.Unknown
    }

    /** This event for this engine, which [to] names. */
    private fun Sending.deliveryTo(
        to: Target,
        targets: List<Target>,
    ) = Delivery(
        occurrence = occurrence.id,
        event = event,
        subject = subject,
        origin = origin,
        claims = to.claimIds,
        publication = publication,
        deadline = deadline,
        everywhere = targets.size > 1,
        causedBy = causedBy,
        brought = arriving?.context,
    )

    private suspend fun choose(sending: Sending): Chosen {
        refusalBefore(sending)?.let { return it }
        val subject = sending.subject
        if (subject is Engine) return Chosen.Targets(listOf(Target(subject.id, emptyMap())))
        val holds =
            holdsOf(sending)
                ?: return if (stopping.value) {
                    STOPPED
                } else {
                    refused(
                        "holders_unknown",
                        "Nobody could tell in time which engine holds the subject.",
                    )
                }
        // Asked once the holders are known: whoever replaces a connection after this has a claim the holders do not name.
        if (!admission.mayGoOn(sending.within)) return Chosen.Result(SendResult.Refused(MOVED.reason))
        val sessions = holds.here.keys + holds.elsewhere.keys - sending.ranFor
        val wanted =
            when (val to = sending.to) {
                SendTo.Every -> sessions
                is SendTo.Connection -> sessions.filterTo(linkedSetOf()) { it == to.session }
                SendTo.Single -> if (sessions.size > 1) return Chosen.Result(SendResult.Ambiguous(sessions)) else sessions
            }
        val targets = targets(holds, wanted).filterNot { sending.ranHere && it.engine == here }
        return if (targets.isEmpty()) Chosen.Result(SendResult.NotHandled) else Chosen.Targets(targets)
    }

    /** Why [sending] goes nowhere, whoever holds its subject. */
    private fun refusalBefore(sending: Sending): Chosen.Result? {
        val to = sending.to
        return when {
            to is SendTo.Connection && !to.session.isOf(sending.subject) -> {
                refused("wrong_target", "The named session is not one of the event's subject.")
            }

            !left(sending.deadline).isPositive() -> {
                refused("expired", "The event was sent too late to run.")
            }

            stopping.value -> {
                STOPPED
            }

            else -> {
                null
            }
        }
    }

    /** Who holds the subject of [sending], or null when that is not known in time. */
    private suspend fun holdsOf(sending: Sending): Holds? {
        // The local rules ran already, so this one gives up on unknown holders before a drain of the subject would.
        val until =
            if (sending.ranHere) {
                minOf(
                    sending.deadline,
                    clock.instant().plus(timings.request.toJavaDuration()),
                )
            } else {
                sending.deadline
            }
        return before(until) { untilStopping { graph.await(HoldsOf(sending.subject)) } }
    }

    /** The engines that hold the [wanted] sessions, the one that has held one longest first and this one last. */
    private fun targets(
        holds: Holds,
        wanted: Set<Session>,
    ): List<Target> {
        val local = holds.here.filterKeys { it in wanted }.mapValues { Claim(it.value, activation.id) }
        val remote =
            holds.elsewhere
                .filterKeys { it in wanted }
                .entries
                .sortedBy { it.value.claimed }
                .groupBy { it.value.holder }
                .map { (engine, held) -> Target(engine, held.associate { it.key to Claim(it.value.claim, it.value.activation) }) }
        return if (local.isEmpty()) remote else remote + Target(here, local)
    }

    private fun refused(
        code: String,
        message: String,
    ) = Chosen.Result(SendResult.Refused(EventReason(code, message)))

    /** One event on its way to one other engine. */
    private inner class Remote(
        private val sending: Sending,
        private val to: Target,
        private val targets: List<Target>,
        private val encoded: Lazy<DeliveredContent>,
    ) {
        /** Everyone the event is for, so an engine knows whether others run it too. */
        private val destinations = targets.map { it.engine } + listOfNotNull(here.takeIf { sending.ranHere })

        /** Whether the engine may have taken the event, so nothing it says later about not having it is proof. */
        private var possible = false

        /** Whether the engine told that it has the event. Asking again then only waits for the result. */
        private var admitted = false
        private var tried = false
        private var pause = timings.backoff

        suspend fun deliver(): Delivered =
            when (val prepared = prepare()) {
                is Prepared.Ready -> attempt(prepared.delivery)
                is Prepared.Failed -> prepared.outcome
            }

        /** Asks once: whoever wants to know asks again later. */
        suspend fun check(): EventAvailability {
            val delivery =
                when (val prepared = prepare()) {
                    is Prepared.Ready -> prepared.delivery
                    is Prepared.Failed -> return (prepared.outcome as? Delivered.Failed ?: SILENT).toAvailability()
                }
            val exchange = wire.exchange(to.engine, sending.action, DeliverEventRequest.CheckWrapper(delivery), timings.request)
            return when (val answer = (exchange as? Exchange.Answer)?.response) {
                is DeliverEventResponse.CheckedWrapper -> answer.value
                is DeliverEventResponse.RefusedErrorWrapper -> answer.value.toFailed().toAvailability()
                else -> SILENT.toAvailability()
            }
        }

        private suspend fun prepare(): Prepared {
            val content =
                try {
                    encoded.value
                } catch (
                    @Suppress("TooGenericExceptionCaught") failure: Exception,
                ) {
                    log.log(Level.WARNING, "${sending.event::class.simpleName} cannot be sent to another engine.", failure)
                    return Prepared.Failed(failed("unportable_event", "The event cannot be sent to another engine."))
                }
            val run = run() ?: return Prepared.Failed(unanswered())
            // A claim of an earlier run says nothing about this one, which was not sent anything for it.
            if (to.claims.isNotEmpty()) {
                to.claims = to.claims.filterValues { it.activation == run }.ifEmpty { return Prepared.Failed(RESTARTED) }
            }
            val delivery =
                EventDelivery(
                    occurrence = sending.occurrence.id.id,
                    sender = sending.occurrence.id.run,
                    origin = sending.origin?.session?.toWire(),
                    content = content,
                    destinations = destinations.map { WireEngineId(value = it.value) },
                    activation = run,
                    claims = to.claims.map { (session, claim) -> ClaimedSession(session = session.toWire(), claim = claim.id) },
                    publication = sending.publication,
                    deadline = sending.deadline,
                    causedBy = sending.causedBy?.toWire(),
                )
            return Prepared.Ready(delivery)
        }

        private suspend fun attempt(delivery: EventDelivery): Delivered {
            var wait = Duration.ZERO
            while (left().isPositive() && (admitted || !stopping.value)) {
                tried = true
                val request = DeliverEventRequest.createDeliver(delivery = delivery, waitMilliseconds = wait.inWholeMilliseconds.toInt())
                when (val exchange = wire.exchange(to.engine, sending.action, request, wait + timings.request)) {
                    Exchange.NotReceived -> {
                        backOff()
                    }

                    Exchange.Lost -> {
                        possible = true
                        backOff()
                    }

                    is Exchange.Refused -> {
                        log.log(Level.WARNING, "${sending.event::class.simpleName} cannot be sent to another engine.", exchange.cause)
                        return if (possible) Delivered.Unknown else UNDELIVERABLE
                    }

                    is Exchange.Answer -> {
                        outcomeOf(exchange.response)?.let { return it }
                        val running = exchange.response == DeliverEventResponse.RUNNING
                        if (running) wait = minOf(timings.poll, left().coerceAtLeast(Duration.ZERO)) else backOff()
                    }
                }
            }
            return unanswered()
        }

        /** The outcome [response] tells, or null when it only says that the engine may have the event. */
        private fun outcomeOf(response: DeliverEventResponse): Delivered? {
            when (response) {
                is DeliverEventResponse.FinishedWrapper -> {
                    return response.value.toDelivered()
                }

                is DeliverEventResponse.RefusedErrorWrapper -> {
                    return if (possible) Delivered.Unknown else response.value.toFailed()
                }

                DeliverEventResponse.RUNNING -> {
                    admitted = true
                    to.turn.leave()
                }

                else -> {}
            }
            possible = true
            return null
        }

        /**
         * The run of the engine the event is for. Its claims name it, unless an earlier run left some behind or the
         * engine itself is the subject. When a claim was made is no proof, so then the engine is asked.
         */
        private suspend fun run(): String? =
            to.claims.values
                .mapTo(hashSetOf()) { it.activation }
                .singleOrNull() ?: describe()

        private suspend fun describe(): String? {
            while (left().isPositive() && !stopping.value) {
                tried = true
                val exchange = wire.exchange(to.engine, sending.action, DeliverEventRequest.DESCRIBE, timings.request)
                ((exchange as? Exchange.Answer)?.response as? DeliverEventResponse.ActivationWrapper)?.let { return it.value }
                backOff()
            }
            return null
        }

        private fun unanswered(): Delivered =
            when {
                possible -> Delivered.Unknown
                stopping.value -> STOPPING
                !tried -> EXPIRED
                else -> failed("engine_unreachable", "The engine did not take the event in time.")
            }

        private fun left(): Duration = left(sending.deadline)

        private suspend fun backOff() {
            val pausing = minOf(pause, left().coerceAtLeast(Duration.ZERO))
            // A pause between requests does no work; the send is counted. It ends early when no try would follow it.
            @Suppress("ForbiddenMethodCall/engineWaits")
            if (admitted) delay(pausing) else withTimeoutOrNull(pausing) { stopping.first { it } }
            pause = minOf(pause * 2, timings.backoffMost)
        }
    }

    private fun left(deadline: Instant): Duration =
        java.time.Duration
            .between(clock.instant(), deadline)
            .toKotlinDuration()

    // The send is counted as work while it waits here.
    @Suppress("ForbiddenMethodCall/engineWaits")
    private suspend fun <T : Any> before(
        deadline: Instant,
        wait: suspend () -> T?,
    ): T? = withTimeoutOrNull(left(deadline).coerceAtLeast(Duration.ZERO)) { wait() }

    /** What [wait] gives, or null once the deployment stops. */
    private suspend fun <T : Any> untilStopping(wait: suspend () -> T): T? =
        merge(flow<T?> { emit(wait()) }, stopping.filter { it }.map { null }).first()

    /** One hold of an engine on a session, and the run of the engine that made it. */
    private data class Claim(
        val id: String,
        val activation: String,
    )

    /** An engine to deliver to and the claims that made it a recipient, none when the engine itself is the subject. */
    private class Target(
        val engine: EngineId,
        var claims: Map<Session, Claim>,
    ) {
        lateinit var turn: Lanes.Turn
        val claimIds: Map<Session, String> get() = claims.mapValues { it.value.id }
    }

    /** An event as it goes to another engine, or why it cannot. */
    private sealed interface Prepared {
        class Ready(
            val delivery: EventDelivery,
        ) : Prepared

        class Failed(
            val outcome: Delivered,
        ) : Prepared
    }

    private sealed interface Chosen {
        class Targets(
            val targets: List<Target>,
        ) : Chosen

        class Result(
            val result: SendResult,
        ) : Chosen
    }

    private companion object {
        val STOPPED = Chosen.Result(SendResult.Refused(STOPPING.reason))
        val UNDELIVERABLE = failed("undeliverable_event", "The event cannot be carried to another engine.")
        val log: Logger = Logger.getLogger(EventDispatch::class.java.name)
    }
}

private val SILENT = failed("engine_unreachable", "The player's server does not answer.")
private val RESTARTED = failed("engine_restarted", "The engine restarted before it took the event.")

/** What sending would have ended with, before any engine was asked. */
private fun SendResult.toAvailability(): EventAvailability =
    when (this) {
        SendResult.NotHandled -> EventAvailability.NO_RECIPIENT
        is SendResult.Ambiguous -> unavailable(EmitRefusal.AmbiguousWrapper(candidates.map { it.toWire() }))
        is SendResult.Refused -> unavailable(EmitRefusal.FailedWrapper(reason.toWire()))
        is SendResult.Answered -> EventAvailability.AVAILABLE
    }

/** What a refusal means when no earlier request can have been taken: the event did not run. */
private fun DeliveryRefusal.toFailed(): Delivered.Failed =
    when (this) {
        DeliveryRefusal.ACTIVATION_CHANGED -> RESTARTED
        DeliveryRefusal.REUSED -> failed("occurrence_reused", "The event's id was used for another event.")
        DeliveryRefusal.EXPIRED -> EXPIRED
        DeliveryRefusal.SATURATED -> failed("saturated", "The engine has too many events to take another.")
        else -> failed("refused", "The engine did not take the event.")
    }
