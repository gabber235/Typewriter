package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.block
import com.typewritermc.playtest.requirement
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.GameMode
import kotlin.time.Duration.Companion.seconds

val ProbeRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "PROBE-2",
        "the first input after a far teleport acts on the world around the new spot",
        demonstrates = Demonstrates.EDGE_CASE,
    ) {
        // Far from the middle of the region, where the claim put the player, so no chunk around it was
        // loaded or sent before this teleport.
        probe.fill(BlockPos(298, 99, 1), BlockPos(302, 99, 9), "stone")
        probe.teleport(player, Position(300.5, 100.0, 2.5))
        probe.gameMode(player, GameMode.CREATIVE)
        val target = probe.block(BlockPos(300, 101, 5), "stone")

        player.aimAt(target)
        player.click(Button.LEFT)

        eventually(5.seconds) { player sees block(target).gone() }
    }
}
