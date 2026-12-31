package com.typewritermc.extensions.basic.events

import com.typewritermc.events.EventKey
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** The subscriptions that are due when [tick] starts. */
private fun TickSchedule.due(tick: Long): List<TickSubscription> = started(tick).map { it.subscription }

/** An interval counts its ticks from the tick its subscription went live, so it first fires one whole interval later. */
val TickScheduleTest by testSuite {
    test("a subscription opened after a tick fires one interval after that tick, then every interval") {
        val schedule = TickSchedule()
        val every =
            object : TickSubscription {
                override val interval = 20
            }
        schedule.started(7)

        schedule.changed(mapOf(EventKey(null, every) to every), emptySet())

        (8L..70L).filter { every in schedule.due(it) } shouldContainExactly listOf(27L, 47L, 67L)
    }

    test("two subscriptions of one interval opened at different ticks keep their own phase, so their load spreads") {
        val schedule = TickSchedule()
        val first =
            object : TickSubscription {
                override val interval = 10
            }
        val second =
            object : TickSubscription {
                override val interval = 10
            }
        schedule.started(100)
        schedule.changed(mapOf(EventKey(null, first) to first), emptySet())
        schedule.started(103)
        schedule.changed(mapOf(EventKey(null, second) to second), emptySet())

        val due = (104L..125L).associateWith { schedule.due(it) }.filterValues { it.isNotEmpty() }

        due shouldBe mapOf(110L to listOf(first), 113L to listOf(second), 120L to listOf(first), 123L to listOf(second))
    }

    test("a closed subscription is never due again, and one opened again counts from its new opening") {
        val schedule = TickSchedule()
        val every =
            object : TickSubscription {
                override val interval = 5
            }
        schedule.started(0)
        schedule.changed(mapOf(EventKey(null, every) to every), emptySet())
        (1L..5L).filter { every in schedule.due(it) } shouldContainExactly listOf(5L)

        schedule.changed(emptyMap(), setOf(EventKey(null, every)))
        (6L..12L).filter { every in schedule.due(it) }.shouldBeEmpty()
        schedule.changed(mapOf(EventKey(null, every) to every), emptySet())

        (13L..22L).filter { every in schedule.due(it) } shouldContainExactly listOf(17L, 22L)
    }

    test("a subscription opened before the first tick the schedule saw counts from the tick before it") {
        val schedule = TickSchedule()
        val every =
            object : TickSubscription {
                override val interval = 4
            }

        schedule.changed(mapOf(EventKey(null, every) to every), emptySet())

        (50L..58L).filter { every in schedule.due(it) } shouldContainExactly listOf(53L, 57L)
    }

    test("EveryTick is due at every tick after its opening") {
        val schedule = TickSchedule()
        schedule.started(3)

        schedule.changed(mapOf(EventKey(null, EveryTick) to EveryTick), emptySet())

        (4L..6L).filter { EveryTick in schedule.due(it) } shouldContainExactly listOf(4L, 5L, 6L)
    }

    test("an interval below one fires at every tick after its opening") {
        val schedule = TickSchedule()
        val every =
            object : TickSubscription {
                override val interval = 0
            }
        schedule.started(9)

        schedule.changed(mapOf(EventKey(null, every) to every), emptySet())

        (10L..12L).filter { every in schedule.due(it) } shouldContainExactly listOf(10L, 11L, 12L)
    }
}
