package com.typewritermc.engine.paper

import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.block
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.wire.GameMode
import kotlin.time.Duration.Companion.seconds

// The pool lends no player of the game Paper before Typewriter's first rollout on it is active, so every
// requirement here runs with the loader and the engine up against the stack.
val PaperRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("GAME-1", "a player on the Paper running Typewriter against the stack breaks a block and sees it go") {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.SURVIVAL)
        val leaves = probe.block(BlockPos(0, 101, 2), "oak_leaves[persistent=true]")

        player.aimAt(leaves)
        player.hold(Button.LEFT, 20.ticks)

        eventually(5.seconds) { player sees block(leaves).gone() }
    }
}
