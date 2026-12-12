package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val ReadinessTest by testSuite {
    test("a Paper whose plugins hold nothing is ready at once") {
        Readiness().verdict(0) shouldBe Readiness.Verdict(null)
    }

    test("a Paper is not ready while a plugin still holds it, such as for a first rollout, and is ready once the hold is released") {
        val readiness = Readiness()
        val rollout = readiness.hold("Typewriter's first rollout to reach active")

        readiness.verdict(0) shouldBe null
        rollout.release()

        readiness.verdict(0) shouldBe Readiness.Verdict(null)
    }

    test("a Paper not ready within its limit names every hold it still waited for") {
        val readiness = Readiness()
        readiness.hold("Typewriter's first rollout to reach active")
        readiness.hold("the loader's registrar")

        readiness.verdict(Readiness.LIMIT_NANOS - 1) shouldBe null
        readiness.verdict(Readiness.LIMIT_NANOS).failure.orEmpty().let {
            it.startsWith("it still waited, 60 s after it connected to the pool, for ") shouldBe true
            listOf("Typewriter's first rollout to reach active", "the loader's registrar").all(it::contains) shouldBe true
        }
    }
}
