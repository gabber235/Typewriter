package com.typewritermc.buildlogic.testing

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

private fun shares(
    vararg seconds: Pair<String, Double>,
    skipped: List<String> = emptyList(),
    listed: Set<String>? = null,
) = TestShares.of(":realm", seconds.map { it.first }.toSet(), seconds.toMap(), skipped, listed)

val TestSharesTest by testSuite {
    test("each suite runs in one group, and the last group runs every suite the others do not name") {
        val shares = shares("a.A" to 40.0, "a.B" to 30.0, "a.C" to 24.0, "a.D" to 18.0, "a.E" to 4.0)

        val parts = (1..GROUPS).map { shares.part(it).shouldNotBeNull() }

        val named = parts.dropLast(1).flatMap { it.only }
        named.distinct().size shouldBe named.size
        parts.last().only.shouldBeEmpty()
        parts.last().except shouldContainExactlyInAnyOrder named
    }

    test("groups take about equally long") {
        val shares = shares(*(1..40).map { "a.S$it" to (it % 7 + 1).toDouble() }.toTypedArray())

        val lengths = shares.groups.map { group -> group.sumOf { shares.seconds(it) } }

        (lengths.max() - lengths.min()).toInt() shouldBeLessThanOrEqual 7
    }

    test("a project with little to run starts one process, which runs everything") {
        val shares = shares("a.A" to 1.0, "a.B" to 1.0)

        shares.part(1) shouldBe Part(only = emptyList(), except = emptyList())
        shares.part(2).shouldBeNull()
    }

    test("a project with fewer suites than its time asks groups for runs each suite once") {
        val shares = shares("a.A" to 100.0)

        shares.part(1) shouldBe Part(only = emptyList(), except = emptyList())
        shares.part(2).shouldBeNull()
    }

    test("the same suites always give the same groups, whatever order they are found in") {
        val found = (1..30).map { "a.S$it" to 5.0 }

        shares(*found.toTypedArray()).groups shouldBe shares(*found.reversed().toTypedArray()).groups
    }

    test("with a list only the listed suites run, and a project without any starts nothing") {
        val some = shares("a.A" to 1.0, "a.B" to 1.0, listed = setOf("a.B"))

        some.part(1) shouldBe Part(only = listOf("a.B"), except = emptyList())
        shares("a.A" to 1.0, listed = emptySet()).part(1).shouldBeNull()
    }

    test("a listed suite the project does not have fails and names it, instead of passing without a run") {
        shouldThrow<IllegalStateException> { shares("a.A" to 1.0, listed = setOf("a.Gone")) }.message shouldContain "a.Gone"
    }

    test("a suite the task leaves out joins no group, and listing it fails") {
        val seconds = arrayOf("a.Measurement" to 900.0, "a.A" to 1.0)

        shares(*seconds, skipped = listOf("a.Measurement*")).part(1) shouldBe Part(emptyList(), emptyList())
        shouldThrow<IllegalStateException> { shares(*seconds, skipped = listOf("a.Measurement*"), listed = setOf("a.Measurement")) }
    }

    test("the suites of a source are its top level ones, by their full name") {
        suitesIn(
            """
            package a.b

            @OptIn(Some::class)
            val FirstTest by testSuite {
                testSuite("inner") { val inner by lazy { 1 } }
            }
            internal val SecondTest by testSuite(testConfig = TestConfig) {}
            val other by lazy { 2 }
            """.trimIndent(),
        ) shouldBe listOf("a.b.FirstTest", "a.b.SecondTest")
    }

    test("the listed suites of a project are the lines that start with its path") {
        listedSuites(":realm\ta.A\n:formula\ta.B\n\n:realm\ta.C\n", ":realm") shouldBe setOf("a.A", "a.C")
        shouldThrow<IllegalStateException> { listedSuites("realm a.A", ":realm") }.message shouldContain "realm a.A"
    }
}
