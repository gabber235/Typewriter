package com.typewritermc.playtest.pool

import com.typewritermc.playtest.pool.PaperLife.Do
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.harness.v1.test_run.LossCause

val PaperLifeTest by testSuite {
    test("once its plugin connected, the Paper hears the regions ahead; only once it is ready is every client told to join it") {
        val paper = PaperLife("paper", setOf("gv-1", "gv-2"))

        val todo = paper.connected()

        todo
            .single()
            .shouldBeInstanceOf<Do.RegionsAhead>()
            .regions.size shouldBe 2
        paper.paperReady() shouldContainExactly listOf(Do.Connect)
    }

    test("a client that reaches the pool joins the Paper only once it is ready, so no player meets a Paper whose engine is not active") {
        val paper = PaperLife("paper", setOf("gv-1"))

        paper.mayJoin() shouldBe false
        paper.connected()
        paper.mayJoin() shouldBe false
        paper.paperReady()
        paper.mayJoin() shouldBe true
    }

    test("a Paper that is not ready fails the game, naming what it still waited for") {
        val paper = PaperLife("paper", setOf("gv-1"))
        paper.connected()

        paper.paperNotReady("it still awaited the engine to be active") shouldContainExactly
            listOf(Do.Fail("paper was not ready: it still awaited the engine to be active", LossCause.NEVER_READY))
    }

    test("each ready client's player serves claims, and the game boots once every client was ready") {
        val paper = PaperLife("paper", setOf("gv-1", "gv-2"))

        paper.ready("gv-1") shouldContainExactly listOf(Do.Free("gv-1"))
        paper.ready("gv-2") shouldContainExactly listOf(Do.Free("gv-2"), Do.Booted)
        paper.ready("gv-1") shouldContainExactly listOf(Do.Free("gv-1"))
    }

    test("a client that comes anew before the boot holds the boot until it is ready again") {
        val paper = PaperLife("paper", setOf("gv-1", "gv-2"))
        paper.ready("gv-1")

        paper.arriving("gv-1")

        paper.ready("gv-2") shouldContainExactly listOf(Do.Free("gv-2"))
        paper.ready("gv-1") shouldContainExactly listOf(Do.Free("gv-1"), Do.Booted)
    }

    test("a client that drops off the Paper is lost, and must be ready again before the game boots") {
        val paper = PaperLife("paper", setOf("gv-1", "gv-2"))
        paper.ready("gv-1")

        paper.dropped("gv-1", "Disconnected") shouldContainExactly
            listOf(Do.Lose("gv-1", "it lost its Paper: Disconnected"))
        paper.ready("gv-2") shouldContainExactly listOf(Do.Free("gv-2"))
        paper.ready("gv-1") shouldContainExactly listOf(Do.Free("gv-1"), Do.Booted)
    }

    test("each attempt stands in a region no earlier attempt got, and Paper hears the regions the next claims get") {
        val paper = PaperLife("paper", setOf("gv-1", "gv-2"))
        val ahead =
            paper
                .connected()
                .filterIsInstance<Do.RegionsAhead>()
                .single()
                .regions

        val first = paper.claim(1)
        val second = paper.claim(2)

        first.region shouldBe ahead.first()
        second.region shouldNotBe first.region
        first.todo.first() shouldBe Do.Claim(1)
        second.todo
            .filterIsInstance<Do.RegionsAhead>()
            .single()
            .regions shouldNotContain second.region
    }

    test(
        "the game fails when the Paper misses its boot limit, exits, closes its pool connection or cannot claim, each loss with its cause",
    ) {
        val paper = PaperLife("paper", setOf("gv-1"))

        paper.bootTimedOut() shouldContainExactly
            listOf(Do.Fail("the game was not ready within ${PaperLife.BOOT_SECONDS} s", LossCause.NEVER_READY))
        paper.exited(137) shouldContainExactly listOf(Do.Fail("paper exited with code 137", LossCause.ExitedWrapper(137)))
        paper.closed() shouldContainExactly
            listOf(Do.Fail("paper closed its pool connection", LossCause.LeftWrapper("it closed its pool connection")))
        paper.failed("paper could not claim gv-1: no such player") shouldContainExactly
            listOf(
                Do.Fail("paper could not claim gv-1: no such player", LossCause.BrokeWrapper("paper could not claim gv-1: no such player")),
            )
    }

    test("a booted game outlives the boot limit") {
        val paper = PaperLife("paper", setOf("gv-1"))
        paper.ready("gv-1")

        paper.bootTimedOut().shouldBeEmpty()
    }
}
