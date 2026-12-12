package com.typewritermc.playtest.client

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val RecordsTest by testSuite {
    test("a marker is answered with the record the next frame sends, which holds what the client handled before the marker") {
        val records = Records()
        records.frameEnded(true)
        val chatLine = records.next()

        records.marked(7)

        records.frameEnded(true) shouldBe Records.Sent(chatLine, listOf(7L))
    }

    test("a marker makes the next frame send a record even when nothing changed, and only that frame") {
        val records = Records()
        records.frameEnded(true)

        records.marked(3)
        records.marked(4)

        records.frameEnded(false) shouldBe Records.Sent(2, listOf(3L, 4L))
        records.frameEnded(false) shouldBe null
    }
}
