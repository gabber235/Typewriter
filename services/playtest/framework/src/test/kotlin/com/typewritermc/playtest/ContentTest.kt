package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainInOrder
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

val ContentTest by testSuite {
    test("content runs on the attempt's Paper before the body, its fact held from the write until the engine there applies it") {
        val game = StandInGame()
        val selection = mutableListOf("written", "removed")
        game.onExpect = { game.attempt.applied(selection.first(), game.ranTo) }
        val content = StandInContent(game.events) { selection.first() }

        val failure =
            game.attempt.outcome(listOf(content)) {
                game.events += "body"
                selection.removeFirst()
                probe.chat(player, "go")
                within(1.ticks) { state("the body ran") { true } }
            }

        failure shouldBe null
        game.events shouldBe
            listOf(
                "write for gv-1",
                "expect content stand-in runs for gv-1",
                "report content stand-in runs for gv-1",
                "body",
                "remove",
                "expect content stand-in runs for gv-1",
                "report content stand-in runs for gv-1",
            )
    }

    test("a body's change to its content runs on Paper before the body goes on") {
        val game = StandInGame()
        var selected = "written"
        game.onExpect = { game.attempt.applied(selected, game.ranTo) }
        val content = StandInContent(game.events) { selected }

        val failure =
            game.attempt.outcome(listOf(content)) {
                selected = "changed"
                this.content.single().change()
                game.events += "body goes on"
                probe.chat(player, "go")
                within(1.ticks) { state("the body ran") { true } }
            }

        failure shouldBe null
        game.events.drop(3).take(4) shouldBe
            listOf(
                "change",
                "expect content stand-in runs for gv-1",
                "report content stand-in runs for gv-1",
                "body goes on",
            )
    }

    test("content waits until its Paper's engine applies the publication selected now, asking the selection again at each") {
        val game = StandInGame()
        val selections = ArrayDeque(listOf("mine", "newer"))
        game.onExpect = {
            game.attempt.applied("old", game.ranTo)
            testScope.launch {
                delay(100)
                game.attempt.applied("newer", game.ranTo)
            }
        }
        val content = StandInContent(game.events) { if (selections.size > 1) selections.removeFirst() else selections.first() }

        val failure =
            game.attempt.outcome(listOf(content)) {
                game.events += "body"
                probe.chat(player, "go")
                within(1.ticks) { state("the body ran") { true } }
            }

        failure shouldBe null
        game.events shouldContainInOrder listOf("report content stand-in runs for gv-1", "body")
    }

    test("content whose publication the Paper's engine never applies fails the attempt before its body, naming both, and is removed") {
        val game = StandInGame()
        game.onExpect = { game.attempt.applied("old", game.ranTo) }
        val content = StandInContent(game.events) { "mine" }

        val failure = game.attempt.outcome(listOf(content)) { game.events += "body" }

        failure.shouldBeInstanceOf<IllegalStateException>().message shouldContain
            "paper-1 still runs publication old, not the selected mine"
        game.events shouldNotContain "body"
        game.events shouldContainInOrder listOf("write for gv-1", "remove")
    }

    test("a body that fails still has its content removed, and fails for its own reason") {
        val game = StandInGame()
        game.onExpect = { game.attempt.applied("mine", game.ranTo) }

        val failure =
            game.attempt.outcome(listOf(StandInContent(game.events))) {
                game.events += "body"
                error("the body broke")
            }

        failure?.message shouldBe "the body broke"
        game.events shouldContainInOrder listOf("body", "remove", "report content stand-in runs for gv-1")
    }

    test("content whose removal fails fails an attempt whose body passed") {
        val game = StandInGame()
        game.onExpect = { game.attempt.applied("mine", game.ranTo) }

        val failure =
            game.attempt.outcome(listOf(StandInContent(game.events, removalFails = true))) {
                probe.chat(player, "go")
                within(1.ticks) { state("the body ran") { true } }
            }

        failure.shouldBeInstanceOf<IllegalStateException>().message shouldContain "could not be removed"
    }

    test("content written before the body starts the first window, which counts from the tick the content went live after") {
        val game = StandInGame()
        game.onExpect = { game.attempt.applied("mine", game.ranTo) }

        val failure =
            game.attempt.outcome(listOf(StandInContent(game.events))) {
                within(10.ticks) { state("the content runs") { true } }
            }

        failure shouldBe null
        game.attempt.steps
            .single { "the content runs" in it.says }
            .says shouldContain "held at tick 1"
    }

    test("a body's change or removal of its content answers the tick it went live after, and the next window counts from it") {
        val game = StandInGame()
        var selected = "written"
        game.onExpect = { game.attempt.applied(selected, game.ranTo) }
        val content = StandInContent(game.events) { selected }
        val marks = mutableListOf<Mark>()

        val failure =
            game.attempt.outcome(listOf(content)) {
                probe.chat(player, "go")
                within(1.ticks) { state("the body ran") { true } }
                selected = "changed"
                marks += this.content.single().change()
                within(5.ticks) { state("the change runs") { true } }
                selected = "removed"
                marks += this.content.single().remove()
            }

        failure shouldBe null
        marks shouldBe listOf(Mark(101), Mark(102))
        game.attempt.steps
            .single { "the change runs" in it.says }
            .says shouldContain "held at tick 1"
    }
}
