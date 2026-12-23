package com.typewritermc.engine.live

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.live.LiveAnswer
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.Because
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.RemovedEventShape
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** Live values are written only for the keys something reads, and their handlers hear each change once. */
val LiveValuesTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val lifecycle = arrayOf(AddedEventShape(), ChangedEventShape(), RemovedEventShape())

    test("a value is written only while something reads it, and its source is open only then") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0, sam to 20.0)
        EventHarness(beats, writer, VigorShape(), held = setOf(alex, sam)).use { events ->
            events.tick()
            beats.open shouldBe false

            val reading = events.observe(LiveValue(vigorKey(alex)))
            beats.beat()
            events.tick()
            beats.open shouldBe true
            writer.asked shouldContainExactly listOf(alex)

            reading.close()
            events.afterGrace()
            events.tick()
            beats.open shouldBe false
            writer.asked shouldContainExactly listOf(alex)
        }
    }

    test("a first read gets its value at the tick end without waiting for the source") {
        val writer = VigorWriter(alex to 20.0)
        EventHarness(Beats(), writer, VigorShape()).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            shouldThrow<NotLoaded> { events.read(LiveValue(vigorKey(alex))) }

            events.tick()

            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 20.0))
        }
    }

    test("a value written only when something happens has none before that") {
        val beats = Beats(mirrors = true)
        EventHarness(beats, VigorWriter(alex to 20.0), VigorShape()).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Absent(Because.Tracking)

            beats.beat()
            events.tick()

            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 20.0))
        }
    }

    test("handlers hear a change once per tick, an equal value not at all, and a lost value as a real removal") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val told = VigorTold()
        EventHarness(beats, writer, VigorShape(), *told.handlers, *lifecycle).use { events ->
            events.tick()
            beats.beat()
            events.tick()

            writer.levels[alex] = 15.0
            beats.beat()
            writer.levels[alex] = 9.0
            beats.beat()
            events.tick()

            writer.levels -= alex
            beats.beat()
            events.tick()

            told.lines shouldContainExactly listOf("added 20.0 by Tracking", "changed 20.0 to 9.0", "removed 9.0 by Value")
        }
    }

    test("another reader of a value tells its handlers nothing") {
        val beats = Beats()
        val told = VigorTold()
        EventHarness(beats, VigorWriter(alex to 20.0), VigorShape(), *told.handlers, *lifecycle).use { events ->
            events.tick()

            val inspecting = events.observe(LiveValue(vigorKey(alex)))
            beats.beat()
            events.tick()
            inspecting.close()
            events.afterGrace()
            beats.beat()
            events.tick()

            told.lines shouldContainExactly listOf("added 20.0 by Tracking")
        }
    }

    test("a quit and a rejoin are tracking, and the rejoin reads the value anew") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val told = VigorTold()
        EventHarness(beats, writer, VigorShape(), *told.handlers, *lifecycle).use { events ->
            events.tick()

            events.leave(alex)
            events.tick()
            writer.levels[alex] = 4.0
            events.join(alex)
            events.tick()

            told.lines shouldContainExactly
                listOf("added 20.0 by Tracking", "removed 20.0 by Tracking", "added 4.0 by Tracking")
        }
    }

    for ((rejoinedAt, addition) in listOf(20.0 to "added 20.0 by Tracking", 4.0 to "added 4.0 by Tracking")) {
        test("a quit and a rejoin inside one tick end the old tracking before the new one, at $rejoinedAt") {
            val writer = VigorWriter(alex to 20.0)
            val told = VigorTold()
            EventHarness(Beats(), writer, VigorShape(), *told.handlers, *lifecycle).use { events ->
                repeat(2) { events.tick() }

                events.leave(alex)
                writer.levels[alex] = rejoinedAt
                events.join(alex)
                repeat(2) { events.tick() }

                told.lines shouldContainExactly listOf("added 20.0 by Tracking", "removed 20.0 by Tracking", addition)
            }
        }
    }

    test("a value whose grace ended is gone before anyone reads it again") {
        val beats = Beats(mirrors = true)
        EventHarness(beats, VigorWriter(alex to 20.0), VigorShape()).use { events ->
            val reading = events.observe(LiveValue(vigorKey(alex)))
            beats.beat()
            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 20.0))

            reading.close()
            events.afterGrace()
            events.observe(LiveValue(vigorKey(alex)))
            shouldThrow<NotLoaded> { events.read(LiveValue(vigorKey(alex))) }

            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Absent(Because.Tracking)
        }
    }

    test("an engine without ticks lets an unread value go on its own and samples it anew for the next reader") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        EventHarness(beats, writer, VigorShape(), ticked = false).use { events ->
            val reading = events.observe(LiveValue(vigorKey(alex)))
            events.settled()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 20.0))

            reading.close()
            events.afterGrace()
            events.settled()
            beats.open shouldBe false
            writer.levels[alex] = 3.0

            events.observe(LiveValue(vigorKey(alex)))
            events.settled()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 3.0))
        }
    }
}
