package com.typewritermc.playtest

import com.typewritermc.playtest.wire.said
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlin.time.Duration.Companion.seconds

val ContentTest by testSuite {
    test("content is written for the attempt's players before its body and removed after it, the last written first") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }
        val events = mutableListOf<String>()

        val failure =
            game.attempt.outcome(listOf(StandInContent(events, "first"), StandInContent(events, "second"))) {
                events += "body"
                probe.chat(player, "Hello")
                eventually(5.seconds) { player sees chat("Hello") }
            }

        failure shouldBe null
        events shouldBe listOf("write first for gv-1", "write second for gv-1", "body", "remove second", "remove first")
    }

    test("a body that changed its content still has it removed once the body ended") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }
        val events = mutableListOf<String>()

        val failure =
            game.attempt.outcome(listOf(StandInContent(events))) {
                content.single().change()
                probe.chat(player, "Hello")
                eventually(5.seconds) { player sees chat("Hello") }
            }

        failure shouldBe null
        events shouldBe listOf("write stand-in for gv-1", "change stand-in", "remove stand-in")
    }

    test("content the body removed is not removed again once the body ended") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }
        val events = mutableListOf<String>()

        val failure =
            game.attempt.outcome(listOf(StandInContent(events))) {
                content.single().remove()
                probe.chat(player, "Hello")
                eventually(5.seconds) { player sees chat("Hello") }
            }

        failure shouldBe null
        events shouldBe listOf("write stand-in for gv-1", "remove stand-in")
    }

    test("a change of content the body already removed is refused and writes nothing") {
        val events = mutableListOf<String>()

        val failure =
            StandInGame().attempt.outcome(listOf(StandInContent(events))) {
                content.single().remove()
                content.single().change()
            }

        failure.shouldBeInstanceOf<RequirementRefused>().message shouldBe "content stand-in was removed, so it cannot change"
        events shouldBe listOf("write stand-in for gv-1", "remove stand-in")
    }

    test("a body that fails still has its content removed, and the attempt fails for the body's own reason") {
        val events = mutableListOf<String>()

        val failure =
            StandInGame().attempt.outcome(listOf(StandInContent(events))) {
                events += "body"
                error("the body broke")
            }

        failure?.message shouldBe "the body broke"
        events shouldBe listOf("write stand-in for gv-1", "body", "remove stand-in")
    }

    test("a write that fails fails the attempt with its cause before the body runs, and the content written before it is removed") {
        val events = mutableListOf<String>()

        val failure =
            StandInGame().attempt.outcome(listOf(StandInContent(events, "first"), StandInContent(events, "second", writeFails = true))) {
                events += "body"
            }

        failure?.message shouldBe "the stand in content second could not be written"
        events shouldBe listOf("write first for gv-1", "write second for gv-1", "remove first")
    }

    test("a write that could not take back what it wrote fails the attempt before its body, and its content counts as left live") {
        val events = mutableListOf<String>()
        val game = StandInGame()

        val failure = game.attempt.outcome(listOf(StandInContent(events, writeLeavesLive = true))) { events += "body" }

        failure.shouldBeInstanceOf<ContentLeftLive>().key shouldBe "stand-in"
        game.attempt.leftLive shouldBe failure
        events shouldBe listOf("write stand-in for gv-1")
    }

    test("content whose removal fails fails an attempt whose body passed, naming the content, and stays left live") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }

        val failure =
            game.attempt.outcome(listOf(StandInContent(mutableListOf(), removalFails = true))) {
                probe.chat(player, "Hello")
                eventually(5.seconds) { player sees chat("Hello") }
            }

        failure.shouldBeInstanceOf<ContentLeftLive>().key shouldBe "stand-in"
        game.attempt.leftLive?.message shouldBe
            "content stand-in is still live, as its removal failed: the stand in content stand-in could not be removed"
    }

    test("a body's own failure comes first when its content's removal fails too, and the content still counts as left live") {
        val game = StandInGame()

        val failure = game.attempt.outcome(listOf(StandInContent(mutableListOf(), removalFails = true))) { error("the body broke") }

        failure?.message shouldBe "the body broke"
        failure?.suppressed?.single().shouldBeInstanceOf<ContentLeftLive>()
        game.attempt.leftLive?.key shouldBe "stand-in"
    }
}
