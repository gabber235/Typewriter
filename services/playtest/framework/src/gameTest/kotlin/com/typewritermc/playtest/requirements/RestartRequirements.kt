package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.PaperLost
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.held
import com.typewritermc.playtest.killPaperWhileItBoots
import com.typewritermc.playtest.offhand
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.runLogs
import com.typewritermc.playtest.ticks
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.test_run.LossCause
import kotlin.io.path.readText

val RestartRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "RESTART-1",
        "an item saved before Paper is killed is still held once Paper boots again",
        restartsPaper = true,
    ) {
        probe.give(player, slot = 0, item = "diamond")
        probe.selectSlot(player, 0)
        probe.save(player)

        restartPaper()

        within(20.ticks) { player sees held("diamond") }
    }

    requirement(
        "RESTART-2",
        "an item given after the last save is gone once Paper is killed, as a crash loses it",
        demonstrates = Demonstrates.EDGE_CASE,
        restartsPaper = true,
    ) {
        probe.give(player, slot = 0, item = "stick")
        probe.selectSlot(player, 0)
        probe.save(player)
        probe.give(player, slot = 40, item = "diamond")
        within(5.ticks) { player sees offhand("diamond") }

        restartPaper()

        // A client back from a restart holds what the new Paper sent it, so the first tick shows it.
        within(1.ticks) {
            player sees held("stick")
            player.never sees offhand("diamond")
        }
    }

    requirement(
        "RESTART-4",
        "a chat line Paper sends a player while it places it back, before its join event, shows from the first tick after a restart",
        demonstrates = Demonstrates.EDGE_CASE,
        restartsPaper = true,
    ) {
        probe.give(player, slot = 0, item = "diamond")
        probe.save(player)

        restartPaper()

        // A crash keeps no advancement, so the saved diamond grants Diamonds! again while Paper fills the inventory,
        // which it does before the join event.
        within(1.ticks) { player sees chat("${player.name} has made the advancement [Diamonds!]") }
    }

    requirement(
        "RESTART-3",
        "a Paper that dies while it boots again fails only its own attempt, naming the cause and its log in the run's logs",
        demonstrates = Demonstrates.FAILURE,
        restartsPaper = true,
    ) {
        val lost = shouldThrow<PaperLost> { killPaperWhileItBoots { restartPaper() } }

        lost.loss.kind shouldBe LossCause.Kind.EXITED_WRAPPER
        lost.report shouldContain "while it booted"
        lost.log.parent shouldBe runLogs
        lost.log.readText() shouldContain "Starting minecraft server"
    }
}
