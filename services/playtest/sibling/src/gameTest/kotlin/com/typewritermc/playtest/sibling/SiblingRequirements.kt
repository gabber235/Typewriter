package com.typewritermc.playtest.sibling

import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

val SiblingRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("SIBLING-1", "a second module's requirement reaches its player on the pool both modules share") {
        probe.chat(player, "Hello from a second module")

        eventually(5.seconds) { player sees chat("Hello from a second module") }
    }
}
