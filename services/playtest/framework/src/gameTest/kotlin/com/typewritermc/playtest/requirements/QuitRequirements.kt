package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Players
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.listed
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.unlisted
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

val QuitRequirements by testSuite(compartment = { GameCompartment }) {
    requirement("QUIT-1", "a player who quits leaves the other player's player list", players = Players.count(2)) {
        val (leaver, stayer) = players
        probe.chat(stayer, "Ready")
        eventually(5.seconds) {
            stayer sees chat("Ready")
            stayer sees listed(leaver)
        }

        leaver.quit()

        eventually(5.seconds) { stayer sees unlisted(leaver) }
    }
}
