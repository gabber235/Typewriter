package com.typewritermc.engine.minecraft.server

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlin.random.Random

private const val SEED = 20_270_101

val TagContentsTest by testSuite {
    test("whatever is in which tag, a report says the same of each tag as the server did") {
        val random = Random(SEED)
        repeat(500) {
            // Few members and many tags, so that equal tags, tags in tags and tags that only overlap all occur.
            val tags = (1..random.nextInt(1, 12)).associate { "tag$it" to (1..6).filterTo(linkedSetOf()) { random.nextBoolean() } }
            withClue(tags) { tags.nested().members() shouldBe tags }
        }
    }

    test("what many tags have in common is said once") {
        val common = (1..1_000).toSet()
        val tags = mapOf("solid" to common, "opaque" to common, "walkable" to common + 1_001, "blue" to setOf(7))

        tags.nested() shouldBe
            mapOf(
                "solid" to TagContents(setOf("opaque"), emptySet()),
                "opaque" to TagContents(emptySet(), common),
                "walkable" to TagContents(setOf("solid"), setOf(1_001)),
                "blue" to TagContents(emptySet(), setOf(7)),
            )
    }
}
