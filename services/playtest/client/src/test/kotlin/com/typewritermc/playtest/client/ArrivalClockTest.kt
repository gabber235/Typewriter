package com.typewritermc.playtest.client

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

val ArrivalClockTest by testSuite {
    test("after a join, what arrives counts from Paper's join tick until a step ping, never from the Paper the client left") {
        val clock = ArrivalClock()
        clock.joined(300)
        clock.pinged(305)
        clock.left()

        clock.joined(520)
        val beforeAnyPing = clock.arrivalTick()
        clock.pinged(521)

        beforeAnyPing shouldBe 521
        clock.arrivalTick() shouldBe 522
    }

    test("a client that has no join tick yet has no tick to stamp what arrives with") {
        val clock = ArrivalClock()
        clock.joined(40)
        clock.left()

        shouldThrow<IllegalStateException> { clock.arrivalTick() }
    }
}
