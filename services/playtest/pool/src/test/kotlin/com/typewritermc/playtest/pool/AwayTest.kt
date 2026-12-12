package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val AwayTest by testSuite {
    test("a quitting player's leave answers its quit") {
        Away.Leaving(request = 7).left() shouldBe Away.Left.QuitDone(7)
    }

    test("a player rejoining Paper that is seen leaving it is lost") {
        Away.Joining(request = 8).left() shouldBe Away.Left.Lost
    }

    test("a player whose attempt ended while it left comes back once Paper saw it go") {
        Away.Leaving(request = null).left() shouldBe Away.Left.ComeBack
    }
}
