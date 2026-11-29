package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.UUID

val ReadinessTest by testSuite {
    val player = UUID.fromString("00000000-0000-0000-0000-000000000001")

    test("a Paper whose plugins hold nothing and whose work is quiet is ready at once") {
        val readiness = Readiness(WorkLedger(ManualWatch()))

        readiness.verdict(0) shouldBe Readiness.Verdict(null)
    }

    test("a Paper is not ready while a plugin still holds it, such as for a first rollout, and is ready once the hold is released") {
        val readiness = Readiness(WorkLedger(ManualWatch()))
        val rollout = readiness.hold("Typewriter's first rollout to reach active")

        readiness.verdict(0) shouldBe null
        rollout.release()

        readiness.verdict(0) shouldBe Readiness.Verdict(null)
    }

    test("a Paper is not ready while counted work is open, for a player or for none, until it ended") {
        val work = WorkLedger(ManualWatch())
        val readiness = Readiness(work)
        val staging = work.begin(null, "loader task staging projection 1a2b")
        val save = work.begin(setOf(player), "save")

        staging.end()
        readiness.verdict(0) shouldBe null
        save.end()

        readiness.verdict(0) shouldBe Readiness.Verdict(null)
    }

    test("work that hung while the Paper started still keeps it from being ready, since it still runs") {
        val watch = ManualWatch()
        val work = WorkLedger(watch)
        val readiness = Readiness(work)
        val staging = work.begin(null, "loader task staging projection 1a2b")

        watch.advance(WorkLedger.HUNG_NANOS)

        readiness.verdict(0) shouldBe null
        staging.end()
        readiness.verdict(0) shouldBe Readiness.Verdict(null)
    }

    test("a Paper not ready within its limit names every hold and every open work it still waited for") {
        val work = WorkLedger(ManualWatch())
        val readiness = Readiness(work)
        readiness.hold("Typewriter's first rollout to reach active")
        work.begin(null, "loader task registrar")

        readiness.verdict(Readiness.LIMIT_NANOS - 1) shouldBe null
        readiness.verdict(Readiness.LIMIT_NANOS) shouldBe
            Readiness.Verdict(
                "it still waited, 60 s after it connected to the pool, for Typewriter's first rollout to reach active, " +
                    "and for its open work: " +
                    "loader task registrar",
            )
    }
}
