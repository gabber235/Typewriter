package com.typewritermc.engine.live

import com.typewritermc.engine.audiences.audience
import com.typewritermc.engine.audiences.audienceParts
import com.typewritermc.engine.events.ChangedWatchedBoolean_startHandler
import com.typewritermc.engine.events.WatchedBooleanLiveShape
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.ChangedEventShape
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** A formula reads the values everyone has at once with `.all`. */
val LiveAllTest by testSuite {
    val alex = protagonist("alex")
    val blair = protagonist("blair")

    class Gathering : AutoCloseable {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0, blair to 20.0)
        val reached = StepsReached()
        val events =
            EventHarness(
                *audienceParts(beats, writer, reached),
                WatchedBooleanLiveShape(),
                ChangedWatchedBoolean_startHandler(),
                ChangedEventShape(),
            )

        init {
            events.join(blair)
        }

        fun publish(vararg resources: PublishedResource) =
            events.publish(
                FormulaPublication(audience("weak", "vigor < 10"), saidEntry("rest", Var.Value(false)), *resources).content(vigorFormulas),
            )

        suspend fun at(vararg vigor: Pair<Protagonist, Double>) {
            writer.levels += vigor
            beats.beat()
            repeat(3) { events.tick() }
        }

        /** How often an entry started for [who]; each player here watches it for themselves. */
        fun started(who: Protagonist): Int = reached.runs.count { it.second == who }

        override fun close() = events.close()
    }

    test("every value there is follows whoever gets one, loses it, quits or comes back") {
        Gathering().use { gathering ->
            gathering.publish(onceTrue("crowd", "inAudience.all.size == 2", next = "rest"))
            gathering.at(alex to 20.0)
            gathering.at(alex to 5.0)
            gathering.started(alex) shouldBe 0

            gathering.at(blair to 5.0)
            gathering.at(blair to 4.0)
            gathering.started(alex) shouldBe 1

            gathering.events.leave(blair)
            gathering.at()
            gathering.events.join(blair)
            gathering.at()
            gathering.started(alex) shouldBe 2
        }
    }

    test("each value says whose it is") {
        Gathering().use { gathering ->
            gathering.publish(onceTrue("other", "inAudience.all.any { it.protagonist != protagonist }", next = "rest"))
            gathering.at(alex to 20.0)
            gathering.at(blair to 5.0)

            gathering.reached.runs shouldContainExactly listOf("rest" to alex)
        }
    }

    test("the values are worked out only while something reads them all") {
        Gathering().use { gathering ->
            gathering.publish(onceTrue("crowd", "inAudience.all.size == 2", next = "rest"))
            gathering.events.tick()
            gathering.beats.open shouldBe true

            gathering.publish()
            gathering.events.tick()
            gathering.events.afterGrace()
            gathering.beats.open shouldBe false
        }
    }
}
