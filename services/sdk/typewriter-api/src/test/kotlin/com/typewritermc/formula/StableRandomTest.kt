package com.typewritermc.formula

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import kotlin.random.nextInt

/** What one identity rolls is part of what the engine and the realm agree on, so these numbers never change by themselves. */
val StableRandomTest by testSuite {
    test("an identity always gives the same numbers") {
        val dice = stableRandom("write")
        List(8) { dice.nextInt(1..6) } shouldBe listOf(4, 3, 2, 3, 5, 5, 2, 2)
        stableRandom("write").nextLong() shouldBe -8648269962492911784L
        stableRandom("write").nextDouble() shouldBe 0.5311763456515728
        stableRandom("write").nextLong(3_000_000_000) shouldBe 1608319916L
        (1..8).shuffled(stableRandom("write")) shouldBe listOf(8, 1, 6, 3, 4, 2, 7, 5)
    }

    test("another identity gives other numbers, also when its parts join to the same text") {
        val long = stableRandom("ab", "c").nextLong()
        stableRandom("a", "bc").nextLong() shouldNotBe long
        stableRandom("abc").nextLong() shouldNotBe long
    }

    test("an identity has one name, and another identity has another") {
        stableId("ab", "c") shouldBe stableId("ab", "c")
        stableId("a", "bc") shouldNotBe stableId("ab", "c")
    }
}
