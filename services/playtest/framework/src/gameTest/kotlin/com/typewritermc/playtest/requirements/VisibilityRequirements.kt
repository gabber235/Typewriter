package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.entity
import com.typewritermc.playtest.requirement
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

val VisibilityRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("SEEN-1", "an entity spawned in front of the player is drawn") {
        probe.fill(BlockPos(-3, 99, -3), BlockPos(3, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        val villager = probe.spawn("villager", Position(0.5, 100.0, 4.5, yaw = 180f))

        eventually(5.seconds) { player sees entity(villager).drawn() }
    }
}
