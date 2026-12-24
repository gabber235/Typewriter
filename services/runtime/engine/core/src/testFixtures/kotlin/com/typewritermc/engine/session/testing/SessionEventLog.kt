package com.typewritermc.engine.session.testing

import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.sessionShapes
import com.typewritermc.engine.evidence.EngineEvidence
import com.typewritermc.events.Event
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.SessionArrived
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.time.Duration
import kotlin.time.TimeSource

/**
 * The event runtime of one harness engine, as a deployment runs it over its session keeper, with an after handler on
 * each core session event of [kinds] that keeps every one it ran, in order. The engine kind has no ticks, so a chain
 * runs at once; demand that ended closes once it stayed unread for [grace] on [time].
 */
class SessionEventLog(
    engine: HarnessEngine,
    scope: CoroutineScope,
    grace: Duration,
    time: TimeSource.WithComparableMarks,
    kinds: List<KClass<out Event>> = listOf(SessionArrived::class, ProtagonistJoined::class, ProtagonistLeft::class),
) : AutoCloseable {
    private val ran = CopyOnWriteArrayList<Event>()
    private val chains = Chains(InFlightWork().of(WorkRuntime("engine")), scope, null)

    /** The runtime, whose engine graph a test may read. */
    val runtime =
        EventRuntime(
            EventParts(
                handlers = kinds.map(::recorder),
                shapes = sessionShapes,
                sources = emptyList(),
                providers = emptyList(),
            ),
            chains,
            engine.keeper,
            OpenTelemetry.noop(),
            scope,
            DemandGrace(grace, time),
            evidence =
                EngineEvidence(OccurrenceSource.Service(engine.keeper.engine.id.value), EngineActivation(engine.activation)),
        )

    /** Every session event the engine ran a handler for so far, in the order the handlers ran. */
    val all: List<Event> get() = ran.toList()

    @Suppress("UNCHECKED_CAST")
    private fun recorder(kind: KClass<out Event>) = after(kind as KClass<Event>) { event, _ -> ran += event }

    override fun close() {
        runtime.close()
        chains.close()
    }
}
