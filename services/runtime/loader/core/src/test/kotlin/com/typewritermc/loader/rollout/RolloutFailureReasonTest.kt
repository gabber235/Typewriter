package com.typewritermc.loader.rollout

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val RolloutFailureReasonTest by testSuite {
    test("a rollout failure explains the original cause below a dependency creation wrapper") {
        IllegalStateException("Could not create EventRuntime", IllegalArgumentException("No provider supplies chat"))
            .rolloutFailureReason() shouldBe "Could not create EventRuntime: No provider supplies chat"
    }

    test("a cycle in an exception chain does not prevent the failed rollout from being reported") {
        val first = IllegalStateException("outer")
        val second = IllegalArgumentException("inner", first)
        first.initCause(second)
        first.rolloutFailureReason() shouldBe "outer: inner"
    }
}
