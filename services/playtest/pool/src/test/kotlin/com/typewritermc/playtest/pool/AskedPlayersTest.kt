package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.PaperAsk

val AskedPlayersTest by testSuite {
    test("a wait for quiet reaches the Paper of the players it names, as the other Paper asks do") {
        val players = listOf("aa4dddb9-a324-3ad7-bf81-dcd752f3b509", "29a4da27-0e3f-3921-a505-f65f4e7e4eb0")

        playersAskedOf(Ask.PaperWrapper(PaperAsk.createQuiet(players = players))) shouldBe players
        playersAskedOf(Ask.PaperWrapper(PaperAsk.createExpect(players = players, fact = "Ledger synced"))) shouldBe players
    }
}
