package com.typewritermc.stored

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val StoredEventsTest by testSuite {
    test("tracking changes only begin and end a live observation") {
        val subscription = StoredSubscription("coins")
        subscription.transition(null, null, 2, Because.Tracking) shouldBe Added(subscription, null, 2, Because.Tracking)
        subscription.transition(null, 2, 2) shouldBe null
        subscription.transition(null, 2, 3) shouldBe Changed(subscription, null, 2, 3)
        subscription.transition(null, 3, null, Because.Tracking) shouldBe Removed(subscription, null, 3, Because.Tracking)
        subscription.transition(null, null, 1) shouldBe Added(subscription, null, 1, Because.Value)
        subscription.transition(null, 1, null) shouldBe Removed(subscription, null, 1, Because.Value)
    }
}
