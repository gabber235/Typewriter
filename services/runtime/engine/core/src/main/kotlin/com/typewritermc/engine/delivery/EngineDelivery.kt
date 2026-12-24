package com.typewritermc.engine.delivery

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.Lineage
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.events.Origin
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import skirout.editor.v1.event.EventAvailability
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import java.time.Instant
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration

/**
 * Events between this engine and the others of its realm: what its rules send ([send]) and its inbox, open while the
 * deployment is active ([register]). The event runtime attaches itself when it is built.
 *
 * The composition root of delivery: each parameter is one collaborator its inbox and dispatch are built from.
 */
@Suppress("LongParameterList")
class EngineDelivery(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val codec: StoredCodec,
    private val messaging: StateFlow<HostedMessagingSession?>,
    realm: String,
    service: String,
    private val scope: CoroutineScope,
    private val work: WorkSource,
    exposed: List<ExposedEvent<*>>,
    private val timings: DeliveryTimings = DeliveryTimings(),
    private val clock: Clock = Clock.systemUTC(),
) : RuntimeRegistrar {
    private val wire = EventWire(messaging, realm, service)
    private val actions = ExposedActions(exposed)

    /** Set while the deployment is no longer the active one: nothing new is tried then. */
    private val stopping = MutableStateFlow(false)
    private lateinit var inbox: EventInbox
    private lateinit var dispatch: EventDispatch
    private lateinit var target: EventTarget

    internal fun attach(
        graph: EngineGraph,
        target: EventTarget,
    ) {
        this.target = target
        val admission = Admission(holding, target, actions, clock, stopping)
        inbox = EventInbox(activation, holding, codec, target, admission, Occurrences(INBOX, clock))
        dispatch = EventDispatch(activation, holding.engine.id, codec, graph, admission, wire, scope, work, timings, clock, stopping)
    }

    /**
     * Sends [event] about [subject], in the order of the calls per subject. Its id and [deadline] stay for all retries.
     * An [action] is one a user asked for: each engine that runs it asks for permission first, and other engines take it
     * only from the panel engine, on the host of the realm. An event of a rule that runs
     * [within] some connections of the subject, by claim id, is refused once one of them is gone.
     */
    @Suppress("LongParameterList") // Each is one independent fact about the one event.
    fun send(
        event: Event,
        subject: Identity,
        to: SendTo,
        origin: Origin?,
        publication: String?,
        deadline: Instant = clock.instant().plus(timings.within.toJavaDuration()),
        action: Boolean = false,
        within: Map<Session, String> = emptyMap(),
    ): Deferred<SendResult> =
        dispatch.send(
            Sending(event, subject, to, origin, publication, UUID.randomUUID().toString(), deadline, action, ranFor = emptySet(), within),
        )

    /**
     * Whether an action a user asks for would be sent and run now. It chooses the recipients as [send] does and asks each
     * what it would check, but runs nothing. With several recipients one that would run it is enough, as [send] tries all.
     */
    @Suppress("LongParameterList") // As [send].
    suspend fun check(
        event: Event,
        subject: Identity,
        to: SendTo,
        origin: Origin,
        publication: String?,
        within: Duration,
    ): EventAvailability {
        val deadline = clock.instant().plus(within.toJavaDuration())
        return dispatch.check(
            Sending(event, subject, to, origin, publication, UUID.randomUUID().toString(), deadline, action = true, ranFor = emptySet()),
        )
    }

    /**
     * Sends [event], which this engine runs itself for the sessions in [ranFor], to every other engine that holds another
     * session of [subject]. Null when this engine has no way to reach another now. It goes to nobody once a connection
     * of the subject that the [lineage] is bound to is gone; an event of a chain without one still reaches the others.
     */
    internal fun forward(
        event: Event,
        subject: Identity,
        lineage: Lineage,
        ranFor: Set<Session>,
    ): Deferred<SendResult>? {
        if (ranFor.isNotEmpty() && messaging.value == null) return null
        val deadline = clock.instant().plus(timings.within.toJavaDuration())
        val occurrence = UUID.randomUUID().toString()
        return dispatch.send(
            Sending(
                event,
                subject,
                SendTo.Every,
                lineage.origin,
                lineage.publication,
                occurrence,
                deadline,
                action = false,
                ranFor,
                lineage.claimsOf(subject),
            ),
        )
    }

    /** Whether a part of this engine lets panel users ask for [event] at all. */
    fun exposes(event: Event): Boolean = actions.exposes(event)

    /** Whether [request] for [event] is permitted now. The engine that runs it asks again. */
    suspend fun permits(
        event: Event,
        request: ActionRequest,
    ): Boolean = actions.permits(event, request)

    /** The event [value] encodes; a value this engine cannot read throws. */
    fun read(value: DataValue): Event = codec.event(value)

    /** Whom [event] is about, or null for an event about nobody. */
    fun subjectOf(event: Event): Identity? = target.subjectOf(event)

    /**
     * Answers the events other engines send this one until cancelled, which is when the deployment quiesces. From then on
     * no send is tried again or for the first time, so nothing of this deployment starts once another one is active.
     */
    suspend fun serve(): Nothing {
        stopping.value = false
        try {
            wire.serve(holding.engine.id, inbox::handle)
        } finally {
            stopping.value = true
        }
    }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    companion object {
        /** What an inbox remembers, and the largest deadline and clock difference it accepts. */
        val INBOX: OccurrenceLimits = OccurrenceLimits(margin = 10.seconds, horizon = 1.minutes, capacity = 20_000)
    }
}
