package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.UUID

val StepPolicyTest by testSuite {
    val claimed = UUID.fromString("00000000-0000-0000-0000-000000000001")
    val free = UUID.fromString("00000000-0000-0000-0000-000000000002")

    test("a free player's client behind the last tick holds back the next tick until it acks it") {
        var granted = 0
        val policy = stepPolicy({ granted++ })
        policy.claim(listOf(claimed))
        policy.acked(claimed, 9, false)
        policy.acked(free, 9, false)
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.stepUntil(claimed, 20, 1)

        policy.run()
        granted shouldBe 0

        policy.acked(free, 10, false)
        policy.run()
        granted shouldBe 1
    }

    test("a client that never acked a tick, still joining, holds back no tick") {
        var granted = 0
        val policy = stepPolicy({ granted++ })
        policy.claim(listOf(claimed))
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.stepUntil(claimed, 20, 1)

        policy.run()

        granted shouldBe 1
    }

    test("a free player's client that stalls for 5 s counts as lost and holds back no tick from then on") {
        var now = 0L
        var granted = 0
        val stalled = mutableListOf<UUID>()
        val policy = stepPolicy({ granted++ }, clock = { now }, reportStalled = { stalled += it })
        policy.claim(listOf(claimed))
        policy.acked(claimed, 9, false)
        policy.acked(free, 9, false)
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.stepUntil(claimed, 20, 1)
        policy.run()

        now = Acks.STALL_NANOS
        policy.run()

        stalled shouldBe listOf(free)
        granted shouldBe 1
    }

    test("a client whose connection closed holds back no tick, though Paper notices its player leave only in a tick") {
        var granted = 0
        val closed = mutableSetOf<UUID>()
        val policy = stepPolicy({ granted++ }, connected = { it !in closed })
        policy.claim(listOf(claimed))
        policy.acked(claimed, 9, false)
        policy.acked(free, 9, false)
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.stepUntil(claimed, 20, 1)

        closed += free
        policy.run()

        granted shouldBe 1
    }

    test("at a pace, a tick a window waits for is granted no sooner than the pace after the tick before it") {
        var now = 0L
        var granted = 0
        val policy = stepPolicy({ granted++ }, clock = { now })
        policy.claim(listOf(claimed))
        policy.pace(50)
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.stepUntil(claimed, 20, 1)
        policy.run()
        granted shouldBe 1
        policy.tickEnded(11)
        policy.acked(claimed, 11, false)

        now = 49_000_000L
        policy.run()
        granted shouldBe 1

        now = 50_000_000L
        policy.run()
        granted shouldBe 2

        policy.pace(0)
        policy.tickEnded(12)
        policy.acked(claimed, 12, false)
        policy.run()
        granted shouldBe 3
    }

    test("a delivery ends with the tick after which its client holds everything sent, however many ticks it took") {
        var granted = 0
        val ended = mutableListOf<Int>()
        val policy = stepPolicy({ granted++ })
        policy.claim(listOf(claimed))
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.deliver(listOf(claimed)) { tick -> ended += tick }

        // Tick 11 ends with nothing left to send, so the step ping of tick 12 goes out after it all.
        for (tick in 11..12) {
            policy.run()
            policy.tickEnded(tick)
            policy.acked(claimed, tick, false)
        }
        ended shouldBe listOf()
        policy.run()

        ended shouldBe listOf(12)
        granted shouldBe 2
    }

    test("a join's tick ping names the last tick that ended before the join, apart from step pings and barriers") {
        val policy = stepPolicy({})
        policy.tickEnded(-1)
        val first = policy.joined(claimed)
        policy.tickEnded(519)

        val ping = policy.joined(free)

        first shouldBe StepPolicy.JOIN_BASE
        ping shouldBe StepPolicy.JOIN_BASE + 520
        (ping < StepPolicy.STEP_BASE) shouldBe true
    }

    test("a claimed player's join holds every tick, idle ones too, until its resume, whose delivery grants the ticks") {
        var granted = 0
        var now = 0L
        val work = WorkLedger(ManualWatch())
        val policy = stepPolicy({ granted++ }, clock = { now }, work = work)
        policy.claim(listOf(claimed))
        policy.tickEnded(10)
        work.tickEnded(10)

        policy.joined(claimed)
        policy.joined(free)
        now += 5_000_000_000L
        policy.run()
        val whileJoining = granted
        policy.resume(listOf(claimed)) {}
        policy.run()

        whileJoining shouldBe 0
        granted shouldBe 1
        work.open() shouldBe listOf()
    }

    test("a resume counts from the last tick that ended before its first player joined, not from when the delivery ended") {
        val back = mutableListOf<Int>()
        val policy = stepPolicy({})
        policy.claim(listOf(claimed, free))
        policy.tickEnded(10)
        policy.joined(claimed)
        policy.tickEnded(11)
        policy.joined(free)
        policy.resume(listOf(claimed, free)) { tick -> back += tick }

        for (tick in 12..13) {
            policy.run()
            policy.tickEnded(tick)
            policy.acked(claimed, tick, false)
            policy.acked(free, tick, false)
        }
        policy.run()

        back shouldBe listOf(10)
    }

    test("a window reading state between its ticks lets no tick run on its Paper, idle or for another window, until it stops") {
        var granted = 0
        val policy = stepPolicy({ granted++ })
        policy.claim(listOf(claimed, free))
        policy.tickEnded(10)
        policy.acked(claimed, 10, false)
        policy.acked(free, 10, false)
        policy.stepUntil(claimed, 11, 1)
        policy.run()
        policy.tickEnded(11)
        policy.acked(claimed, 11, false)
        policy.acked(free, 11, false)
        // Tick 11's barrier goes out; the window now reads its state checks before it asks for tick 12.
        policy.run()

        policy.run()
        policy.stepUntil(free, 20, 2)
        policy.run()
        granted shouldBe 1

        policy.stop(claimed)
        policy.run()
        granted shouldBe 2
    }

    test("each player of a window whose tick already ran gets its barrier at once, though another player of it took its own first") {
        val barriers = mutableListOf<Pair<UUID, Int>>()
        val policy = stepPolicy({}, barrier = { player, id -> barriers += player to id })
        policy.claim(listOf(claimed, free))
        policy.tickEnded(13)
        policy.acked(claimed, 13, false)
        policy.acked(free, 13, false)

        policy.stepUntil(claimed, 11, 3)
        policy.run()
        policy.stepUntil(free, 11, 4)
        policy.run()

        barriers shouldBe listOf(claimed to 3, free to 4)
    }

    test("a claimed player who left keeps its counted work holding the next tick until its attempt is released") {
        var granted = 0
        val work = WorkLedger(ManualWatch())
        // A second in, the idle tick is due unless work holds it.
        val policy = stepPolicy({ granted++ }, clock = { 1_000_000_000L }, work = work)
        policy.claim(listOf(claimed))
        policy.tickEnded(10)
        work.tickEnded(10)
        policy.lose(claimed)

        work.begin(setOf(claimed), "session take")
        policy.run()
        granted shouldBe 0

        policy.release(listOf(claimed))
        policy.run()
        granted shouldBe 1
    }

    test("a settle whose players are still not quiet 20 ticks in reports their open work hung and completes") {
        val paper = InstantTicks(from = 10)
        paper.policy.claim(listOf(claimed))
        var hop = paper.work.park(setOf(claimed), "chain loop")
        var settled = false

        paper.policy.settle(listOf(claimed)) { settled = true }
        // A trigger cycle with no wait: each hop parks the next before it ends.
        while (!settled && paper.tick < 100) {
            val next = paper.work.park(setOf(claimed), "chain loop")
            hop.end()
            hop = next
            paper.policy.run()
        }

        paper.tick shouldBe 30
        // The hop still open when the settle ran out is the one parked after the 20th tick.
        paper.hung shouldBe listOf(WorkLedger.Hung(setOf(claimed), "chain loop", 30, WorkLedger.Limit.SETTLE))
    }

    test("a settle whose players turn quiet within 20 ticks completes with nothing hung") {
        val paper = InstantTicks(from = 10)
        paper.policy.claim(listOf(claimed))
        val chain = paper.work.park(setOf(claimed), "chain wait")
        var settled = false

        paper.policy.settle(listOf(claimed)) { settled = true }
        while (!settled && paper.tick < 100) {
            if (paper.tick == 29) chain.end()
            paper.policy.run()
        }

        paper.tick shouldBe 29
        paper.hung shouldBe emptyList()
    }
}
