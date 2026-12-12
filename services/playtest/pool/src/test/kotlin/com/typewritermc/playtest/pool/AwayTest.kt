package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.harness.v1.test_run.LossCause

val AwayTest by testSuite {
    test("a quitting player's leave answers its quit") {
        Away.Leaving(request = 7).left("Disconnected") shouldBe Away.Left.QuitDone(7)
    }

    test("a player whose attempt ended while it left comes back once Paper saw it go") {
        Away.Leaving(request = null).left("Disconnected") shouldBe Away.Left.ComeBack
    }

    test("a player Paper sees leave on no quit loses its client for Paper's reason, as a frozen client Paper timed out") {
        null.left("Timed out") shouldBe Away.Left.Lost(LossCause.LeftPaperWrapper("timed out"))
        Away.Gone.left("Disconnected") shouldBe Away.Left.Lost(LossCause.LeftPaperWrapper("disconnected"))
    }

    test("a player rejoining Paper that is seen leaving it is lost") {
        Away.Joining(request = 8).left("Disconnected") shouldBe Away.Left.Lost(LossCause.LeftPaperWrapper("disconnected"))
    }
}
