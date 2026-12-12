package com.typewritermc.engine.session.testing

import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.testing.ManualTicks
import com.typewritermc.engine.events.testing.testShapes
import com.typewritermc.events.EnginePart
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.LiveResolver
import com.typewritermc.events.Source
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkObserver
import com.typewritermc.loader.api.work.WorkRuntime
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration
import kotlin.time.TimeSource

/**
 * The event runtime of one harness engine with ticks, as a Paper deployment runs it over its session keeper: hand written
 * [parts] and the test event shapes. A chain parks until the test ends a tick with [ticks]; [parked] names each chain in
 * the order it parked. Demand that ended closes once it stayed unread for [grace] on [time].
 */
class TickedEvents(
    engine: HarnessEngine,
    scope: CoroutineScope,
    grace: Duration,
    time: TimeSource.WithComparableMarks,
    parts: List<EnginePart>,
) : AutoCloseable {
    val ticks = ManualTicks()
    private val work = InFlightWork()
    private val parkedNames = CopyOnWriteArrayList<String>()
    private val observing =
        work.observe(
            object : WorkObserver {
                override fun began(item: WorkItem) {
                    if (item.kind == WorkKind.Parked) parkedNames += item.name.removePrefix("chain ")
                }

                override fun ended(
                    item: WorkItem,
                    failure: Throwable?,
                ) = Unit
            },
        )
    private val chains = Chains(work.of(WorkRuntime("engine")), scope, ticks)

    /** The runtime, whose engine graph a test may read. */
    val runtime =
        EventRuntime(
            EventParts(
                handlers = parts.filterIsInstance<HandlerPlan<*>>(),
                shapes = testShapes,
                sources = parts.filterIsInstance<Source<*, *>>(),
                live = parts.filterIsInstance<LiveResolver<*>>(),
            ),
            chains,
            engine.keeper,
            OpenTelemetry.noop(),
            scope,
            DemandGrace(grace, time),
        )

    /** The name of every chain that parked so far, in the order each parked. */
    val parked: List<String> get() = parkedNames.toList()

    /** Makes [content] the applied publication. */
    fun publish(content: EngineContent) = runtime.publish(content)

    override fun close() {
        runtime.close()
        chains.close()
        observing.close()
    }
}
