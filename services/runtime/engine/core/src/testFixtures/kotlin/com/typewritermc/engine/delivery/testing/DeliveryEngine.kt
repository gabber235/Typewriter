package com.typewritermc.engine.delivery.testing

import com.typewritermc.engine.delivery.DeliveryTimings
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.testing.Duel
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.testShapes
import com.typewritermc.engine.session.testing.HarnessEngine
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.stored.StoredCodec
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.completeWith
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * One run of an engine of [sessions] with its inbox open, as an active deployment has it. Its rule keeps every message it
 * [heard], in the order the rule ran, and then does [onSaid]. Closing stops the run and leaves its sessions' keys.
 */
class DeliveryEngine private constructor(
    private val sessions: SessionHarness,
    val engine: HarnessEngine,
    val delivery: EngineDelivery,
    val messaging: StateFlow<HostedMessagingSession?>,
    parts: List<EnginePart>,
) : AutoCloseable {
    private val messages = CopyOnWriteArrayList<String>()
    private val asked = Channel<suspend () -> Unit>(Channel.UNLIMITED)
    private val chains = Chains(InFlightWork().of(WorkRuntime("engine")), sessions.store.scope, null)
    private val rules =
        listOf(
            after(Said::class) { said, _ ->
                messages += said.message
                onSaid(said)
            },
            after(Duel::class) { _, _ -> asked.receive()() },
        )
    private val serving: Job

    @Volatile
    var onSaid: suspend (Said) -> Unit = {}

    val runtime =
        EventRuntime(
            EventParts(
                handlers = rules + parts.filterIsInstance<HandlerPlan<*>>(),
                shapes = testShapes,
                sources = emptyList(),
                providers = emptyList(),
            ),
            chains,
            engine.keeper,
            OpenTelemetry.noop(),
            sessions.store.scope,
            DemandGrace(SessionHarness.DEMAND_GRACE, sessions.store.time),
            delivery = delivery,
        )

    init {
        serving = sessions.store.scope.launch { delivery.serve() }
    }

    val heard: List<String> get() = messages.toList()

    /** Sends [event] as a rule on this engine does and returns what the rule was told. */
    suspend fun send(
        event: Event,
        to: SendTo = SendTo.Single,
    ): SendResult {
        val result = CompletableDeferred<SendResult>()
        asked.send { result.completeWith(runCatching { com.typewritermc.events.send(event, to) }) }
        runtime.emit(Duel(protagonist("alex"), protagonist("bob")))
        return result.await()
    }

    /** Applies a publication named [id] with no content. */
    fun publish(id: String) =
        runtime.publish(
            object : EngineContent by EngineContent.EMPTY {
                override val publication = id
            },
        )

    override fun close() {
        serving.cancel()
        runtime.close()
        chains.close()
        engine.keeper.close()
    }

    companion object {
        /** Short waits, so a lost answer is noticed soon, and enough time for a broker under load. */
        val TIMINGS =
            DeliveryTimings(
                request = 2.seconds,
                poll = 1.seconds,
                backoff = 50.milliseconds,
                backoffMost = 200.milliseconds,
                within = 20.seconds,
            )

        val CODEC: StoredCodec by lazy { FormulaPublication(saidEntry("start")).content().values.run { StoredCodec(catalog, bindings) } }

        /** Starts engine [id] with the sessions in [online] and [parts] beside its own rule, its messages going through [wrap]. */
        suspend fun start(
            sessions: SessionHarness,
            id: String,
            online: Map<Session, Instant> = emptyMap(),
            parts: List<EnginePart> = emptyList(),
            timings: DeliveryTimings = TIMINGS,
            wrap: (MessageTransport) -> MessageTransport = { it },
        ): DeliveryEngine {
            val engine = sessions.engine(id, online)
            val messaging =
                MutableStateFlow(sessions.messaging().let { it.copy(communicator = it.communicator.over(wrap)) }).asStateFlow()
            val delivery =
                EngineDelivery(
                    EngineActivation(engine.activation),
                    engine.keeper,
                    CODEC,
                    messaging,
                    sessions.realm,
                    sessions.store.scope,
                    timings,
                    sessions.store.clock(),
                )
            return DeliveryEngine(sessions, engine, delivery, messaging, parts)
        }
    }
}
