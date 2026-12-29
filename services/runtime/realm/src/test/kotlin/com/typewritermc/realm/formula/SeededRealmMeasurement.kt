package com.typewritermc.realm.formula

import com.typewritermc.realm.search.RARE_NOTES
import com.typewritermc.realm.search.measureFilteredReads
import com.typewritermc.realm.search.measureNoteSearches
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
import io.kotest.matchers.ints.shouldBeGreaterThan
import io.kotest.matchers.ints.shouldBeLessThan
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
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
// Ranked searches of authored resources are measured on realms of notes. Each gives the range, order and total a full scan
// gives. A search prepares only the text of its own unsaved edits, and a commit only that of the note it changed. The heap
// prepared text keeps is measured as the slope between two sizes: its characters and a fixed number of bytes per note.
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

    test(
        "every ranked search of a large realm gives what a full scan gives, prepares only its unsaved edits and after a " +
            "commit only the changed note, and prepared text keeps at most $BYTES_PER_PREPARED_NOTE heap bytes per note " +
            "besides its characters",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 15.minutes),
    ) {
        // Loads the classes a search needs, so the heap of the first measured realm does not count them.
        measureNoteSearches(200)
        val small = measureNoteSearches(2_000)
        val large = measureNoteSearches(8_000)
        val overhead = (large.retainedBytes - small.retainedBytes) - (large.characters - small.characters)
        val overheadPerNote = overhead / (large.size - small.size)
        println("prepared text heap bytes per note besides its characters $overheadPerNote")

        assertSoftly {
            listOf(small, large).forEach { costs ->
                costs.searches.forEach { withClue(it.label) { it.answers shouldBe setOf(it.expected) } }
                withClue("texts prepared by commits in a realm of ${costs.size}") { costs.preparedSinceCold shouldBe listOf(1, 2) }
                // What the searches above are worth: the words are as rare and as common as they are meant to be.
                costs.rare.expected.range shouldBe RARE_NOTES
                costs.noMatch.expected.total shouldBe 0
                costs.broad.expected.total shouldBeGreaterThan costs.size * 9 / 10
                costs.oneLetter.expected.total shouldBeGreaterThan costs.size * 9 / 10
            }
            withClue("heap bytes per note besides its characters") { overheadPerNote shouldBeLessThanOrEqual BYTES_PER_PREPARED_NOTE }
        }
    }

    test(
        "a read with a filter over a large realm gives what a full scan of its links gives",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 5.minutes),
    ) {
        val costs = listOf(2_000, 8_000).flatMap { measureFilteredReads(it) }

        assertSoftly {
            costs.forEach { cost ->
                withClue(cost.label) {
                    cost.answers shouldBe setOf(cost.expected)
                    cost.expected.second shouldBeGreaterThan 0
                }
            }
        }
    }
}

/** How many elements one round of churn adds and deletes, and how many rounds follow the warm up. */
private const val CHURN_ELEMENTS = 50
private const val CHURN_ROUNDS = 10

/** What one more stored broken formula may add to a commit: its binding asks again for each name it could not bind. */
private const val STEPS_PER_BROKEN_FORMULA = 4L

/**
 * The most live heap prepared text may keep per note besides its characters, which take one byte each. An estimate from
 * object sizes: about 130 bytes for two strings and their holder and 100 for the note's place in the map, with room above.
 */
private const val BYTES_PER_PREPARED_NOTE = 400L
