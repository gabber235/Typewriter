package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.UUID

val DeliveriesTest by testSuite {
    val steve = UUID(0, 1)
    val alex = UUID(0, 2)

    test("a delivery is done at the end of the next tick once nothing is left to send, behind every task queued before") {
        val queued = mutableListOf<Runnable>()
        val deliveries = Deliveries({ true }, queued::add)
        var done = false
        deliveries.deliver(listOf(steve)) { done = true }

        done shouldBe false
        deliveries.tickEnded()
        done shouldBe false
        queued.forEach(Runnable::run)

        done shouldBe true
    }

    test("a delivery waits while something is left to send one of its players, and is done once it was sent") {
        val pending = mutableSetOf(alex)
        val queued = mutableListOf<Runnable>()
        val deliveries = Deliveries({ it !in pending }, queued::add)
        var done = false
        deliveries.deliver(listOf(steve, alex)) { done = true }

        deliveries.tickEnded()
        queued shouldBe listOf()
        pending.clear()
        deliveries.tickEnded()
        queued.forEach(Runnable::run)

        done shouldBe true
    }

    test("a player who left holds back no delivery, and a delivery is done once") {
        val queued = mutableListOf<Runnable>()
        val deliveries = Deliveries({ it != alex }, queued::add)
        var done = 0
        deliveries.deliver(listOf(steve, alex)) { done++ }

        deliveries.lose(alex)
        deliveries.tickEnded()
        deliveries.tickEnded()
        queued.forEach(Runnable::run)

        done shouldBe 1
    }
}
