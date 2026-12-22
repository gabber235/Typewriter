package com.typewritermc.stored

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val StoredEventsTest by testSuite {
    test("equal values emit nothing and assignment and clearing default to value changes") {
        val subscription = StoredSubscription("coins")
        subscription.transition(null, 2, 2) shouldBe null
        subscription.transition(null, null, 1) shouldBe Added(subscription, null, 1, Because.Value)
        subscription.transition(null, 1, null) shouldBe Removed(subscription, null, 1, Because.Value)
    }
}
