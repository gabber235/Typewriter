package com.typewritermc.engine.delivery

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.launch

/** Who may go when on lanes whose turns end in any order. */
val LanesTest by testSuite {
    test("LANE-1 a turn given up in the middle or at the end lets nobody pass the one still going") {
        val lanes = Lanes()
        val gone = mutableListOf<String>()
        val first = lanes.enter("player")
        val middle = lanes.enter("player")
        val third = lanes.enter("player")
        val last = lanes.enter("player")
        val waiting = { name: String, turn: Lanes.Turn ->
            testScope.backgroundScope.launch {
                turn.await()
                gone += name
            }
        }
        waiting("first", first)
        waiting("third", third)

        middle.leave()
        last.leave()
        waiting("new", lanes.enter("player"))
        waiting("other lane", lanes.enter("other"))
        testScope.testScheduler.runCurrent()
        gone shouldBe listOf("first", "other lane")

        first.leave()
        testScope.testScheduler.runCurrent()
        gone shouldBe listOf("first", "other lane", "third")
        third.leave()
        third.leave()
        testScope.testScheduler.runCurrent()
        gone shouldBe listOf("first", "other lane", "third", "new")
    }
}
