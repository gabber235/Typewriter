package com.typewritermc.realm.edit

import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import com.typewritermc.realm.testing.link
import com.typewritermc.realm.testing.medianWork
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.text
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.assertSoftly
import io.kotest.assertions.withClue
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import kotlin.time.Duration.Companion.minutes

// A realm's scale gates on a chain of resources through an acyclic relation, all of them heap bytes or graph work, never
// wall clock time. The heap a realm keeps grows by a fixed number of bytes per resource, measured as the slope between
// two chain sizes so the fixed cost of a realm cancels out. A label edit and a resource added under the chain's root cost
// no more graph work in a chain four times as long; a resource added under the chain's leaf reruns the cycle check of
// every ancestor, so its work may grow with them, by at most a fixed amount each. A chain of a hundred thousand
// resources loads, checks and closes into a cycle.
val LongChainMeasurement by testSuite {
    test(
        "a chain of 100,000 resources through an acyclic relation stays editable and closing it into a cycle blocks publishing on it",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 15.minutes),
    ) {
        val (chain, seed) = chainOf(100_000)
        RealmFixture.of(chainCatalog(), seed).use { realm ->
            realm
                .commit(EditIntent.createSetValue(at = at(chain.first(), "label"), value = DataValue.StringValueWrapper("head")))
                .shouldBeCommitted()
            realm.resources.getValue(chain.first()).text("label") shouldBe "head"

            realm
                .commit(EditIntent.createSetValue(at = at(chain.last(), "first"), value = link(PAIR_FIRST, chain.first())))
                .shouldBeCommitted()
            realm.blockers().filter { it.code == "relation_cycle" }.mapTo(hashSetOf()) { it.resource } shouldBe
                chain.mapTo(hashSetOf()) { it.value }
        }
    }

    test(
        "a realm keeps at most $BYTES_PER_RESOURCE heap bytes per resource of a chain; in a chain four times as long a " +
            "label edit and a resource added under its root cost no more graph work, and a resource added under its leaf " +
            "costs at most $WORK_PER_ANCESTOR graph work per ancestor",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 20.minutes),
    ) {
        val small = measureChain(5_000)
        val large = measureChain(20_000)
        val perResource = (large.retainedBytes - small.retainedBytes) / (large.size - small.size)
        println("chain heap bytes per resource $perResource")

        assertSoftly {
            withClue("heap bytes per resource") { perResource shouldBeLessThanOrEqual BYTES_PER_RESOURCE }
            withClue("label edit graph work") { large.labelEdits.medianWork() shouldBeLessThanOrEqual small.labelEdits.medianWork() }
            withClue("added under the root graph work") {
                large.addedUnderRoot.medianWork() shouldBeLessThanOrEqual small.addedUnderRoot.medianWork()
            }
            listOf(small, large).forEach { chain ->
                withClue("added under the leaf of a chain of ${chain.size}, graph work") {
                    chain.addedUnderLeaf.medianWork() shouldBeLessThanOrEqual WORK_PER_ANCESTOR * chain.size
                }
            }
        }
    }
}

/**
 * The graph work a resource added under a chain's leaf may cost per ancestor: each ancestor's cycle check, its structure,
 * whether it holds content and its check row are marked and cleaned, eight steps, with room for the edit's fixed cost.
 */
private const val WORK_PER_ANCESTOR = 9L

/** The most live heap a realm may keep per resource of a chain. */
private const val BYTES_PER_RESOURCE = 9_500L
