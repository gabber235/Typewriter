package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.held
import com.typewritermc.playtest.requirement
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.wire.GameMode
import kotlin.time.Duration.Companion.seconds

val HotbarRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("HOTBAR-1", "scrolling the wheel down selects the next hotbar slot") {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.CREATIVE)
        probe.give(player, slot = 0, item = "spyglass")
        probe.give(player, slot = 1, item = "stick")
        probe.selectSlot(player, 0)

        player.scroll(-1)

        eventually(5.seconds) { player sees held("stick") }
    }
}
