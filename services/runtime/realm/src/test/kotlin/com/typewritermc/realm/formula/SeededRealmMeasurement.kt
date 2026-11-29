package com.typewritermc.realm.formula

import com.typewritermc.realm.testing.NAME_KINDS
import com.typewritermc.realm.testing.SeededSize
import com.typewritermc.realm.testing.measureChurn
import com.typewritermc.realm.testing.measureSeeded
import com.typewritermc.realm.testing.medianWork
import com.typewritermc.realm.testing.medianWorkOn
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.assertSoftly
import io.kotest.assertions.withClue
import io.kotest.inspectors.forAll
import io.kotest.matchers.ints.shouldBeLessThan
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import kotlin.time.Duration.Companion.minutes

// Prints its numbers for the pull request and asserts the layer's gates on them, all of them graph work or bytes, never
// wall clock time, which varies with the machine. A commit costs what it touched, not what the realm holds: in a realm
// twice the size, the graph work of a commit's binding and view install and of the check pass it starts is no larger for
// a value edit, for an element added to the shared page, renamed or removed, also the part of it spent on names. Reply
// sizes and the graph work of judging the reply's finding sets are printed only: the reply judges every stored finding
// set on every commit (FindingFreshness, SavedAuthoringState), and both gates move with the reply's rebuild. The
// graph work unrelated broken formulas add does not grow with the realm: a realm twice the size adds no more for one
// broken formula, nor for twenty, and each of the nineteen more adds at most a few steps, as a commit's binding asks
// again for the names of every stored broken formula; a broken formula checks less, so what it adds can be below zero.
// The findings of a reply with 20 broken formulas stay under 1 MB.
// Commit and pass times are printed only, and so is the heap a round of churn on the shared page keeps: the graph keeps
// every result it computed, also those only a deleted element could reach, and freeing them is a recorded follow-up.
val SeededRealmMeasurement by testSuite {
    // Thousands of resources seed, bind and check for real, twice, which outlasts the default minute.
    test(
        "in a seeded realm twice the size a value edit and an added, renamed or removed element cost no more graph work, " +
            "also on names, one or twenty unrelated broken formulas add no more, each a few steps at most, and findings " +
            "stay under 1 MB",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 30.minutes),
    ) {
        val small = measureSeeded(SeededSize(names = 500, holders = 500, contentHolders = 100))
        val large = measureSeeded(SeededSize(names = 1000, holders = 1000, contentHolders = 200))

        assertSoftly {
            withClue("value edit graph work") { large.valueEdits.medianWork() shouldBeLessThanOrEqual small.valueEdits.medianWork() }
            withClue("added element graph work") { large.added.medianWork() shouldBeLessThanOrEqual small.added.medianWork() }
            withClue("renamed element graph work") { large.renamed.medianWork() shouldBeLessThanOrEqual small.renamed.medianWork() }
            withClue("removed element graph work") { large.removed.medianWork() shouldBeLessThanOrEqual small.removed.medianWork() }
            mapOf(
                "added" to (small.added to large.added),
                "renamed" to (small.renamed to large.renamed),
                "removed" to (small.removed to large.removed),
            ).forEach { (edit, costs) ->
                withClue("$edit element graph work on names") {
                    costs.second.medianWorkOn(NAME_KINDS) shouldBeLessThanOrEqual costs.first.medianWorkOn(NAME_KINDS)
                }
            }
            large.twentyBroken.forAll { it.findingBytes shouldBeLessThan 1_000_000 }
            large.extraForOne shouldBeLessThanOrEqual small.extraForOne
            large.extraForTwenty shouldBeLessThanOrEqual small.extraForTwenty
            large.extraForTwenty - large.extraForOne shouldBeLessThanOrEqual 19L * STEPS_PER_BROKEN_FORMULA
        }
    }

    test(
        "rounds of $CHURN_ELEMENTS elements added to a seeded realm's shared page and deleted again leave its resources as " +
            "they were, and the live heap each round keeps is printed",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 30.minutes),
    ) {
        measureChurn(SeededSize(names = 500, holders = 500, contentHolders = 100), rounds = CHURN_ROUNDS, perRound = CHURN_ELEMENTS)
    }
}

/** How many elements one round of churn adds and deletes, and how many rounds follow the warm up. */
private const val CHURN_ELEMENTS = 50
private const val CHURN_ROUNDS = 10

/** What one more stored broken formula may add to a commit: its binding asks again for each name it could not bind. */
private const val STEPS_PER_BROKEN_FORMULA = 4L
