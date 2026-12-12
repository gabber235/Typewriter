package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.entity
import com.typewritermc.playtest.requirement
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.wire.GameMode
import kotlin.time.Duration.Companion.seconds

val EntityRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("ENTITY-1", "attacking an entity the crosshair rests on hurts it") {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.CREATIVE)
        val pig = probe.spawn("pig", Position(0.5, 100.0, 2.5, yaw = 180f))

        player.aimAt(pig)
        player.click(Button.LEFT)

        eventually(5.seconds) { player sees entity(pig).hurt() }
    }
}
