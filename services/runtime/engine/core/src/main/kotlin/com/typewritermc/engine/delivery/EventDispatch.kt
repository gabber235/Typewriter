package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.Holding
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
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.event.ClaimedSession
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.DeliveryRefusal
import skirout.editor.v1.event.EventDelivery
import java.time.Clock
import java.time.Instant
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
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
    val occurrence: String,
    val deadline: Instant,
)

/**
 * Sends events to the engines holding their subject. The recipients are chosen once, from one revision of who holds
 * what, and are never added to. Each gets the event at most once: a request is repeated only to the same run of the
 * engine, which joins it to the first. When an answer was lost and that run is gone, the outcome is unknown.
 *
 * Events about one subject are admitted by each engine in the order they were sent here; other subjects do not wait.
 *
 * Built once by [EngineDelivery] from what the deployment provides: each parameter is one collaborator.
 */
@Suppress("LongParameterList")
internal class EventDispatch(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val codec: StoredCodec,
    private val graph: EngineGraph,
    private val target: EventTarget,
    private val wire: EventWire,
    private val scope: CoroutineScope,
    private val timings: DeliveryTimings,
    private val clock: Clock,
) {
    private val lanes = Lanes()
    private val here = holding.engine.id

    fun send(sending: Sending): Deferred<SendResult> {
        val lane = (sending.subject as? Session)?.protagonist ?: sending.subject
        val choosing = lanes.enter(lane)
        return scope.async {
            val chosen =
                try {
                    choosing.await()
                    // An engine's turn starts before the subject's ends, so two events reach it in the order they were sent.
                    choose(sending).also { if (it is Chosen.Targets) it.targets.forEach { to -> to.turn = lanes.enter(lane to to.engine) } }
                } finally {
                    choosing.leave()
                }
            when (chosen) {
                is Chosen.Result -> chosen.result
                is Chosen.Targets -> SendResult.Answered(deliver(sending, chosen.targets))
            }
        }
    }

    private suspend fun deliver(
        sending: Sending,
        targets: List<Target>,
    ): Map<Recipient, Delivered> =
        coroutineScope {
            val encoded = lazy { codec.encode(sending.event) }
            targets
                .map { to ->
                    async {
                        try {
                            to.turn.await()
                            val outcome = if (to.engine == here) runHere(sending, to) else Remote(sending, to, targets, encoded).run()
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
    ): Delivered {
        if (!holding.stillHolds(to.claims)) return MOVED
        val running = target.deliver(sending.event, sending.origin, sending.publication)
        to.turn.leave()
        return before(sending.deadline) { running.await() } ?: Delivered.Unknown
    }

    private suspend fun choose(sending: Sending): Chosen {
        val subject = sending.subject
        if (subject is Engine) return Chosen.Targets(listOf(Target(subject.id, null, emptyMap())))
        val holds =
            before(sending.deadline) { graph.await(HoldsOf(subject)) }
                ?: return refused("holders_unknown", "Nobody could tell in time which engine holds the subject.")
        val sessions = holds.here.keys + holds.elsewhere.keys
        val wanted =
            when (val to = sending.to) {
                SendTo.Every -> sessions
                is SendTo.Connection -> sessions.filterTo(linkedSetOf()) { it == to.session }
                SendTo.Single -> if (sessions.size > 1) return Chosen.Result(SendResult.Ambiguous(sessions)) else sessions
            }
        return Chosen.Targets(targets(holds, wanted))
    }

    private fun targets(
        holds: Holds,
        wanted: Set<Session>,
    ): List<Target> {
        val local = holds.here.filterKeys { it in wanted }
        // One engine has one run at a time. Rows of an earlier run are stale, so each run keeps its own claims.
        val remote =
            holds.elsewhere
                .filterKeys { it in wanted }
                .entries
                .groupBy { it.value.holder }
                .map { (engine, held) ->
                    val current = held.maxBy { it.value.claimed }.value.activation
                    Target(engine, current, held.filter { it.value.activation == current }.associate { it.key to it.value.claim })
                }
        return if (local.isEmpty()) remote else remote + Target(here, activation.id, local)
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
        private val encoded: Lazy<skirout.editor.v1.type_catalog.DataValue>,
    ) {
        /** Whether the engine may have taken the event, so nothing it says later about not having it is proof. */
        private var possible = false
        private var pause = timings.backoff

        suspend fun run(): Delivered {
            val event =
                try {
                    encoded.value
                } catch (
                    @Suppress("TooGenericExceptionCaught") failure: Exception,
                ) {
                    log.log(Level.WARNING, "${sending.event::class.simpleName} cannot be sent to another engine.", failure)
                    return failed("unportable_event", "The event cannot be sent to another engine.")
                }
            val run = to.activation ?: describe() ?: return unanswered()
            val delivery =
                EventDelivery(
                    occurrence = sending.occurrence,
                    sender = activation.id,
                    origin = sending.origin?.session?.toWire(),
                    event = event,
                    destinations = targets.map { WireEngineId(value = it.engine.value) },
                    activation = run,
                    claims = to.claims.map { (session, claim) -> ClaimedSession(session = session.toWire(), claim = claim) },
                    publication = sending.publication,
                    deadline = sending.deadline,
                )
            return attempt(delivery)
        }

        private suspend fun attempt(delivery: EventDelivery): Delivered {
            var wait = Duration.ZERO
            while (left().isPositive()) {
                val request = DeliverEventRequest.createDeliver(delivery = delivery, waitMilliseconds = wait.inWholeMilliseconds.toInt())
                when (val exchange = wire.exchange(to.engine, request, wait + timings.request)) {
                    Exchange.NotReceived -> {
                        backOff()
                    }

                    Exchange.Lost -> {
                        possible = true
                        backOff()
                    }

                    is Exchange.Answer -> {
                        when (val response = exchange.response) {
                            DeliverEventResponse.RUNNING -> {
                                possible = true
                                to.turn.leave()
                                wait = minOf(timings.poll, left().coerceAtLeast(Duration.ZERO))
                            }

                            is DeliverEventResponse.FinishedWrapper -> {
                                return response.value.toDelivered()
                            }

                            is DeliverEventResponse.RefusedErrorWrapper -> {
                                return if (possible) Delivered.Unknown else response.value.toFailed()
                            }

                            else -> {
                                possible = true
                                backOff()
                            }
                        }
                    }
                }
            }
            return unanswered()
        }

        /** The current run of an engine that is the subject itself, which no session claim names. */
        private suspend fun describe(): String? {
            while (left().isPositive()) {
                val exchange = wire.exchange(to.engine, DeliverEventRequest.DESCRIBE, timings.request)
                ((exchange as? Exchange.Answer)?.response as? DeliverEventResponse.ActivationWrapper)?.let { return it.value }
                backOff()
            }
            return null
        }

        private fun unanswered(): Delivered =
            if (possible) Delivered.Unknown else failed("engine_unreachable", "The engine did not take the event in time.")

        private fun left(): Duration = left(sending.deadline)

        private suspend fun backOff() {
            // A pause between requests does no work; the chain that sent the event is counted.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(minOf(pause, left().coerceAtLeast(Duration.ZERO)))
            pause = minOf(pause * 2, timings.backoffMost)
        }
    }

    private fun left(deadline: Instant): Duration =
        java.time.Duration
            .between(clock.instant(), deadline)
            .toKotlinDuration()

    // The sending chain is counted as work while it waits here.
    @Suppress("ForbiddenMethodCall/engineWaits")
    private suspend fun <T : Any> before(
        deadline: Instant,
        wait: suspend () -> T,
    ): T? = withTimeoutOrNull(left(deadline).coerceAtLeast(Duration.ZERO)) { wait() }

    /** An engine to deliver to: its run, null while unknown, and the claims that made it a recipient. */
    private class Target(
        val engine: EngineId,
        val activation: String?,
        val claims: Map<Session, String>,
    ) {
        lateinit var turn: Lanes.Turn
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
        val log: Logger = Logger.getLogger(EventDispatch::class.java.name)
    }
}

/** What a refusal means when no earlier request can have been taken: the event did not run. */
private fun DeliveryRefusal.toFailed(): Delivered.Failed =
    when (this) {
        DeliveryRefusal.ACTIVATION_CHANGED -> failed("engine_restarted", "The engine restarted before it took the event.")
        DeliveryRefusal.REUSED -> failed("occurrence_reused", "The event's id was used for another event.")
        DeliveryRefusal.EXPIRED -> failed("expired", "The event reached the engine too late.")
        DeliveryRefusal.SATURATED -> failed("saturated", "The engine has too many events to take another.")
        else -> failed("refused", "The engine did not take the event.")
    }
