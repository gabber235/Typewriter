package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.Cell
import com.typewritermc.formula.testing.GeneratedGraph
import com.typewritermc.formula.testing.QueryBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.change
import com.typewritermc.formula.testing.forkWith
import com.typewritermc.formula.testing.mergesAfterStaging
import com.typewritermc.formula.testing.mergesFirstOfMany
import com.typewritermc.testkit.search
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.long
import io.kotest.property.checkAll
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread
import kotlin.random.Random

/**
 * The whole contract in one sentence: whatever the graph reused, it answers what a graph that has seen nothing else
 * would answer. Every check tries the same graphs, and every night new ones; a failure this finds becomes an example in
 * TrackedGraphTest.
 */
val TrackedGraphPropertyTest by testSuite {
    /** Every check tries the same cases; change the seed only on purpose. */
    val config = search(seed = 4_127_660_391L, short = 75, fullLength = 2_000)

    test("after any sequence of input changes, every query equals a fresh computation") {
        checkAll(config, Arb.long()) { seed ->
            val random = Random(seed)
            val generated = GeneratedGraph(random)
            val graph = TrackedGraph(generated.cells(random))
            generated.outcomes(graph) shouldBe generated.outcomes(TrackedGraph(graph.cells))
            repeat(12) {
                graph.change(*generated.changes(random).toTypedArray())
                generated.outcomes(graph) shouldBe generated.outcomes(TrackedGraph(graph.cells))
            }
        }
    }

    test("a group whose member runs anew while the group is cleaned is found again, on a case that once failed") {
        val random = Random(3_976_503_684_113_263_602L)
        val generated = GeneratedGraph(random)
        val graph = TrackedGraph(generated.cells(random))
        generated.outcomes(graph) shouldBe generated.outcomes(TrackedGraph(graph.cells))
        repeat(12) {
            graph.change(*generated.changes(random).toTypedArray())
            generated.outcomes(graph) shouldBe generated.outcomes(TrackedGraph(graph.cells))
        }
    }

    test("on a fresh graph, reading the queries in any order gives the same outcomes") {
        checkAll(config, Arb.long()) { seed ->
            val random = Random(seed)
            val generated = GeneratedGraph(random)
            val cells = generated.cells(random)
            val order = generated.queries.indices.shuffled(random)
            generated.outcomes(TrackedGraph(cells), order) shouldBe generated.outcomes(TrackedGraph(cells))
        }
    }

    test(
        "after any changes and any overlay, every fork query equals a fresh computation over the fork's environment, " +
            "and every base query one over the base's, read in any interleaving",
    ) {
        checkAll(config, Arb.long()) { seed ->
            val random = Random(seed)
            val generated = GeneratedGraph(random)
            val base = generated.usedGraph(random)
            // Sometimes the base still has changes nobody checked when the fork is made.
            if (random.nextBoolean()) base.change(*generated.changes(random).toTypedArray())
            val forked = base.forkWith(*generated.changes(random).toTypedArray())
            // Base and fork read in any interleaving, so the base checks its changes while the fork reads.
            val order = (generated.queries.indices.map { it to true } + generated.queries.indices.map { it to false }).shuffled(random)
            val answers = order.associateWith { (index, fromFork) -> generated.outcome(if (fromFork) forked else base, index) }
            generated.queries.indices.map { answers.getValue(it to true) } shouldBe generated.outcomes(TrackedGraph(forked.cells))
            generated.queries.indices.map { answers.getValue(it to false) } shouldBe generated.outcomes(TrackedGraph(base.cells))
        }
    }

    test(
        "while its base and the fork itself move on in any interleaving, every fork query equals a fresh computation " +
            "over the fork's environment, and every base query one over the base's",
    ) {
        checkAll(config, Arb.long()) { seed ->
            val random = Random(seed)
            val generated = GeneratedGraph(random)
            val base = generated.usedGraph(random)
            if (random.nextBoolean()) base.change(*generated.changes(random).toTypedArray())
            val forked = base.forkWith(*generated.changes(random).toTypedArray())
            repeat(8) {
                when (random.nextInt(3)) {
                    0 -> {
                        base.change(*generated.changes(random).toTypedArray())
                    }

                    1 -> {
                        forked.change(*generated.changes(random).toTypedArray())
                    }

                    else -> {}
                }
                // Some queries in some order, so what each graph holds when the other moves differs from step to step.
                val order =
                    (generated.queries.indices.map { it to true } + generated.queries.indices.map { it to false })
                        .filter { random.nextInt(3) != 0 }
                        .shuffled(random)
                for ((index, fromFork) in order) {
                    val graph = if (fromFork) forked else base
                    generated.outcome(graph, index) shouldBe generated.outcome(TrackedGraph(graph.cells), index)
                }
            }
        }
    }

    test(
        "a fork merged after it staged any changes, while the base read any queries in between, leaves a base whose every " +
            "query equals a fresh computation, also after changes that follow",
    ) {
        checkAll(config, Arb.long()) { seed -> mergesAfterStaging(seed) }
    }

    test("a merge that installs a group the base found while the fork regrouped its members, on a case that once failed") {
        mergesAfterStaging(8_230_312_094_299_098_613L)
    }

    test(
        "of many forks made at one revision and read in any interleaving with the base, only the first merges; the base " +
            "advances to each later one instead, and every query equals a fresh computation, also after changes that follow",
    ) {
        checkAll(config, Arb.long()) { seed -> mergesFirstOfMany(seed) }
    }

    test("of many forks, the first merged after the base found a group the fork regrouped, on a case that once failed") {
        mergesFirstOfMany(3_555_617_493_922_776_336L)
    }

    test("once the base is reset, every read of a fork throws a stale revision") {
        checkAll(config, Arb.long()) { seed ->
            val random = Random(seed)
            val generated = GeneratedGraph(random)
            val base = generated.usedGraph(random)
            val forked = base.forkWith(*generated.changes(random).toTypedArray())
            generated.outcomes(forked)
            base.reset(base.cells)
            generated.outcomes(forked).toSet() shouldBe setOf(StaleRevision::class)
        }
    }

    test("after a fork is merged, and after any changes that follow, every query equals a fresh computation") {
        checkAll(config, Arb.long()) { seed ->
            val random = Random(seed)
            val generated = GeneratedGraph(random)
            val base = generated.usedGraph(random)
            val forked = base.forkWith(*generated.changes(random).toTypedArray())
            generated.outcomes(forked)
            base.merge(forked) shouldBe true
            generated.outcomes(base) shouldBe generated.outcomes(TrackedGraph(base.cells))
            repeat(4) {
                base.change(*generated.changes(random).toTypedArray())
                generated.outcomes(base) shouldBe generated.outcomes(TrackedGraph(base.cells))
            }
        }
    }

    test("reads running on many threads during advances never see a mix of two revisions") {
        // left and right always hold the same value, so every answer of one revision is zero.
        val left = QueryBench().chain(40, Cell("left"))
        val right = QueryBench().chain(40, Cell("right"))
        val difference = QueryBench().query("difference") { read(left.last()) - read(right.last()) }
        val graph = TrackedGraph(cells("left" to 0, "right" to 0))
        val wrong = ConcurrentLinkedQueue<Result<Int>>()
        val advancing = AtomicBoolean(true)
        val readers =
            List(4) {
                thread {
                    while (advancing.get()) {
                        // A read overtaken by an advance gives no answer at all.
                        val outcome = runCatching { graph.pin(GraphWork()).read(difference) }
                        if (outcome.getOrNull() != 0 && outcome.exceptionOrNull() !is StaleRevision) wrong += outcome
                    }
                }
            }
        repeat(500) { step -> graph.change("left" to step, "right" to step) }
        advancing.set(false)
        readers.forEach { it.join() }
        wrong.shouldBeEmpty()
    }
}
