package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldStartWith
import java.nio.file.Files
import kotlin.io.path.createFile

val PaperReadinessTest by testSuite {
    test("a Paper that awaits nothing is ready at once") {
        PaperReadiness(mapOf()).verdict(0) shouldBe PaperReadiness.Verdict(null)
    }

    test("a Paper is not ready while a file it awaits is missing, and is ready once the file exists") {
        val active = Files.createTempDirectory("game-engine").resolve("active")
        val readiness = PaperReadiness(mapOf("Typewriter's engine on this Paper to be active" to active))

        readiness.verdict(0) shouldBe null
        active.createFile()

        readiness.verdict(0) shouldBe PaperReadiness.Verdict(null)
    }

    test("a Paper not ready within its limit names everything it still awaited") {
        val dir = Files.createTempDirectory("game-engine")
        val readiness =
            PaperReadiness(
                mapOf(
                    "Typewriter's engine on this Paper to be active" to dir.resolve("active"),
                    "the sibling's world to load" to dir.resolve("world"),
                ),
            )

        readiness.verdict(PaperReadiness.LIMIT_NANOS - 1) shouldBe null
        val failure = readiness.verdict(PaperReadiness.LIMIT_NANOS)?.failure.orEmpty()

        failure shouldStartWith "it still awaited, 60 s after it connected to the pool, "
        failure shouldContain "Typewriter's engine on this Paper to be active (${dir.resolve("active")})"
        failure shouldContain "the sibling's world to load (${dir.resolve("world")})"
    }
}
