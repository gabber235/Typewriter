package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Players
import com.typewritermc.playtest.backToBack
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.held
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

val WipeRequirements by testSuite(compartment = { GameCompartment }) {
    backToBack(
        "WIPE-INVENTORY",
        "an attempt finds none of the items the attempt before it gave its players",
        players = Players.wholePool,
        first = {
            // Each give is the latest stimulus, so each player's stick is checked right after its own give.
            players.forEach {
                probe.give(it, 0, "stick")
                eventually(5.seconds) { it sees held("stick") }
            }
        },
        then = {
            probe.chat(players, "Fresh")
            eventually(5.seconds) {
                players.forEach {
                    it sees chat("Fresh")
                    it.never sees held("stick")
                }
            }
        },
    )
}
