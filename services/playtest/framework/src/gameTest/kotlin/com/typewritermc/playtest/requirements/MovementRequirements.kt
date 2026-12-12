package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.camera
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.wire.GameMode
import skirout.harness.v1.wire.KeyboardKey
import kotlin.time.Duration.Companion.seconds

val MovementRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("MOVE-1", "holding the sneak key lowers the view") {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.SURVIVAL)

        player.hold(KeyboardKey.LEFT_SHIFT, 6.ticks)

        eventually(5.seconds) { player sees camera.sank() }
    }
}
