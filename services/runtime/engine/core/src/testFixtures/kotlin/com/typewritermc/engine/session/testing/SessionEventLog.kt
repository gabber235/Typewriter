package com.typewritermc.engine.session.testing

import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistJoinedEventShape
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.ProtagonistLeftEventShape
import com.typewritermc.events.SessionArrived
import com.typewritermc.events.SessionArrivedEventShape
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.time.Duration
import kotlin.time.TimeSource

/**
 * The event runtime of one harness engine, as a deployment runs it over its session keeper, with an after handler on each
 * core session event that keeps every one it ran, in order. The engine kind has no ticks, so a chain runs at once; demand
 * that ended closes once it stayed unread for [grace] on [time].
 */
class SessionEventLog(
    engine: HarnessEngine,
    scope: CoroutineScope,
    grace: Duration,
    time: TimeSource.WithComparableMarks,
) : AutoCloseable {
    private val ran = CopyOnWriteArrayList<Event>()
    private val chains = Chains(InFlightWork().of(WorkRuntime("engine")), scope, null)

    /** The runtime, whose engine graph a test may read. */
    val runtime =
        EventRuntime(
            EventParts(
                handlers = listOf(recorder(SessionArrived::class), recorder(ProtagonistJoined::class), recorder(ProtagonistLeft::class)),
                shapes = listOf(SessionArrivedEventShape(), ProtagonistJoinedEventShape(), ProtagonistLeftEventShape()),
                sources = emptyList(),
                live = emptyList(),
            ),
            chains,
            engine.keeper,
            OpenTelemetry.noop(),
            scope,
            DemandGrace(grace, time),
        )

    /** Every session event the engine ran a handler for so far, in the order the handlers ran. */
    val all: List<Event> get() = ran.toList()

    private fun <E : Event> recorder(event: KClass<E>): AfterHandler<E> =
        object : AfterHandler<E> {
            override val event = event
            override val params = emptyList<Param>()
            override val subscription: HandlerSubscription? = null

            override suspend fun run(
                event: E,
                values: List<Any?>,
            ) {
                ran += event
            }
        }

    override fun close() {
        runtime.close()
        chains.close()
    }
}
