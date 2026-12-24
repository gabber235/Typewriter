package com.typewritermc.engine.live

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.ChangedWatchedBoolean_startHandler
import com.typewritermc.engine.events.FormulaEventEntry
import com.typewritermc.engine.events.FormulaEventEntryDefinition
import com.typewritermc.engine.events.WatchedBooleanLiveShape
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** An entry that starts [next] when [source] becomes true. */
internal fun onceTrue(
    id: String,
    source: String,
    next: String,
    page: String = "sequence",
    names: Array<String> = emptyArray(),
): PublishedResource =
    PublishedResource(
        id,
        FormulaEventEntryDefinition.id.use(),
        FormulaEventEntry(
            page = Ref(ResourceId(page)),
            name = id,
            placement = GraphPlacement(),
            formula = Var.Computed(formula(source, *names)),
            triggers = links(listOf(next)),
        ),
    )

/** An entry whose formula is watched runs when what it gives changes, and only then. */
val WatchedFormulaTest by testSuite {
    val alex = protagonist("alex")

    fun step(id: String) = saidEntry(id, Var.Value(false))

    class Watching(
        vigor: Double,
        clock: TestClock = TestClock(),
    ) : AutoCloseable {
        val beats = Beats()
        val writer = VigorWriter(alex to vigor)
        val reached = StepsReached()
        val events =
            EventHarness(
                beats,
                writer,
                VigorShape(),
                WatchedBooleanLiveShape(),
                // Another source part that names the same type brings the same shape.
                WatchedBooleanLiveShape(),
                ChangedWatchedBoolean_startHandler(),
                AddedEventShape(),
                ChangedEventShape(),
                RemovedEventShape(),
                reached.handler,
                clock = clock,
            )

        fun publish(vararg resources: PublishedResource) = events.publish(FormulaPublication(*resources).content(vigorFormulas))

        suspend fun at(vigor: Double?) {
            if (vigor == null) writer.levels -= alex else writer.levels[alex] = vigor
            beats.beat()
            repeat(3) { events.tick() }
        }

        override fun close() = events.close()
    }

    test("a formula that becomes true starts its entry once, for each time it does") {
        Watching(vigor = 20.0).use { watching ->
            watching.publish(onceTrue("weak", "vigor < 10", next = "rest"), step("rest"))
            for (vigor in listOf(20.0, 5.0, 4.0, 20.0, 3.0)) watching.at(vigor)

            watching.reached.runs shouldContainExactly listOf("rest" to alex, "rest" to alex)
        }
    }

    test("a change runs only the entry whose formula it is") {
        Watching(vigor = 20.0).use { watching ->
            watching.publish(
                onceTrue("weak", "vigor < 10", next = "rest"),
                onceTrue("weaker", "vigor < 5", next = "collapse"),
                step("rest"),
                step("collapse"),
            )
            watching.at(20.0)
            watching.at(7.0)
            watching.reached.names shouldContainExactly listOf("rest")

            watching.at(2.0)
            watching.reached.names shouldContainExactly listOf("rest", "collapse")
        }
    }

    test("a formula that is true at a join has not become true, and a quit is no change") {
        Watching(vigor = 5.0).use { watching ->
            watching.publish(onceTrue("weak", "vigor < 10", next = "rest"), step("rest"))
            watching.at(5.0)
            watching.events.leave(alex)
            watching.at(5.0)
            watching.events.join(alex)
            watching.at(5.0)

            watching.reached.names.shouldBeEmpty()
        }
    }

    test("a value that is gone leaves a formula without one, unless the formula says what then") {
        Watching(vigor = 20.0).use { watching ->
            watching.publish(
                onceTrue("strict", "vigor < 10", next = "rest"),
                onceTrue("lenient", "(vigor.orNull ?: 0.0) < 10", next = "vanish"),
                step("rest"),
                step("vanish"),
            )
            watching.at(20.0)
            watching.at(null)
            watching.at(5.0)

            watching.reached.names shouldContainExactly listOf("vanish")
        }
    }

    test("a formula is watched only for who its book applies to, and only while an entry has it") {
        Watching(vigor = 20.0).use { watching ->
            watching.publish(
                *pagedBook("closed", Var.Value(false)),
                onceTrue("weak", "vigor < 10", next = "rest", page = "closed page"),
                step("rest"),
            )
            watching.at(20.0)
            watching.at(5.0)
            watching.reached.names.shouldBeEmpty()
            watching.beats.open shouldBe false

            watching.publish(onceTrue("weak", "vigor < 10", next = "rest"), step("rest"))
            watching.events.tick()
            watching.beats.open shouldBe true

            watching.publish(step("rest"))
            watching.events.tick()
            watching.events.afterGrace()
            watching.beats.open shouldBe false
        }
    }

    test("a formula that reads the clock starts its entry when its time comes, by the runtime's own ticks") {
        val clock = TestClock()
        Watching(vigor = 20.0, clock).use { watching ->
            watching.publish(
                definition("opening", instant, Var.Value(clock.evaluationTime() + 2.seconds)),
                onceTrue("open", "now >= opening", next = "rest", names = arrayOf("opening")),
                step("rest"),
            )
            repeat(3) { watching.events.tick() }
            watching.reached.names.shouldBeEmpty()

            // Nothing else changes the graph, so only the clock the formula demands can start the entry.
            clock += 2.seconds
            withContext(Dispatchers.Default) {
                withTimeout(10.seconds) {
                    while (watching.reached.names.isEmpty()) {
                        delay(20.milliseconds)
                        watching.events.tick()
                    }
                }
            }
            watching.reached.names shouldContainExactly listOf("rest")
        }
    }
}
