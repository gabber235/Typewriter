package com.typewritermc.engine.delivery

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.events.Event
import com.typewritermc.events.Origin
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.Identity
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import java.time.Instant
import java.util.UUID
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
    messaging: StateFlow<HostedMessagingSession?>,
    realm: String,
    private val scope: CoroutineScope,
    private val timings: DeliveryTimings = DeliveryTimings(),
    private val clock: Clock = Clock.systemUTC(),
) : RuntimeRegistrar {
    private val wire = EventWire(messaging, realm)
    private lateinit var inbox: EventInbox
    private lateinit var dispatch: EventDispatch
    private lateinit var target: EventTarget

    internal fun attach(
        graph: EngineGraph,
        target: EventTarget,
    ) {
        this.target = target
        inbox = EventInbox(activation, holding, codec, target, INBOX, clock)
        dispatch = EventDispatch(activation, holding, codec, graph, target, wire, scope, timings, clock)
    }

    /** Sends [event] about [subject], in the order of the calls per subject. Its id and [deadline] stay for all retries. */
    fun send(
        event: Event,
        subject: Identity,
        to: SendTo,
        origin: Origin?,
        publication: String?,
        deadline: Instant = clock.instant().plus(timings.within.toJavaDuration()),
    ): Deferred<SendResult> = dispatch.send(Sending(event, subject, to, origin, publication, UUID.randomUUID().toString(), deadline))

    /** The event [value] encodes; a value this engine cannot read throws. */
    fun read(value: DataValue): Event = codec.event(value)

    /** Whom [event] is about, or null for an event about nobody. */
    fun subjectOf(event: Event): Identity? = target.subjectOf(event)

    /** Answers the events other engines send this one until cancelled. */
    suspend fun serve(): Nothing = wire.serve(holding.engine.id, inbox::handle)

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    companion object {
        /** What an inbox remembers, and the largest deadline and clock difference it accepts. */
        val INBOX: OccurrenceLimits = OccurrenceLimits(margin = 10.seconds, horizon = 1.minutes, capacity = 20_000)
    }
}
