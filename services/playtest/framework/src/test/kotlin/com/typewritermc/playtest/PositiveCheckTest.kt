package com.typewritermc.playtest

import com.typewritermc.playtest.wire.said
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.harness.v1.test_run.AttemptPolicy
import kotlin.time.Duration.Companion.seconds

val PositiveCheckTest by testSuite {
    test("a body that only causes something is refused for making no positive check, and the refusal is never retried") {
        var ran = 0

        val verdict =
            AttemptPolicy.RerunFailuresWrapper(4).attempt(quarantined = false) {
                ran++
                StandInGame().attempt.outcome { probe.chat(player, "Hello") }
            }

        val failed = verdict.shouldBeInstanceOf<Verdict.Failed>()
        ran shouldBe 1
        val refused = failed.failures.single().shouldBeInstanceOf<RequirementRefused>()
        refused.message shouldContain "made no positive check"
    }

    test("a window whose check held is a positive check: its body passes, and the same body without it is refused") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }
        val unchecked = StandInGame().apply { reacts = { said(it, "Hello") } }

        val held =
            game.attempt.outcome {
                probe.chat(player, "Hello")
                eventually(5.seconds) { player sees chat("Hello") }
            }
        val stimulusOnly = unchecked.attempt.outcome { probe.chat(player, "Hello") }

        held shouldBe null
        stimulusOnly.shouldBeInstanceOf<RequirementRefused>()
    }
}
