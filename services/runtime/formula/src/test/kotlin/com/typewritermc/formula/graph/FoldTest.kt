package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.Cells
import com.typewritermc.formula.testing.TableBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.changeRows
import com.typewritermc.formula.testing.forkRows
import com.typewritermc.formula.testing.freshComputation
import com.typewritermc.formula.testing.read
import com.typewritermc.testkit.search
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.long
import io.kotest.property.checkAll
import kotlin.random.Random

val FoldTest by testSuite {
    test("a sum applies one changed row by taking its old value out and putting its new one in, at any number of rows") {
        listOf(10, 1_000).forEach { size ->
            val tables = TableBench()
            val sum = tables.sum("sum", CellTable, listOf("r"))
            val graph = TrackedGraph(cells(*Array(size) { "r/$it" to 1 }))
            graph.read(sum).total shouldBe size
            val applied = tables.applied(sum)
            graph.changeRows("r/5" to 11)
            graph.read(sum).total shouldBe size + 10
            tables.applied(sum) - applied shouldBe 2
        }
    }

    test("a sum applies an added and a removed row, and ignores a row outside its prefix") {
        val tables = TableBench()
        val sum = tables.sum("sum", CellTable, listOf("quest"))
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "quest/d" to 4, "other/c" to 3))
        graph.read(sum).total shouldBe 7
        val applied = tables.applied(sum)
        graph.changeRows("quest/c" to 10, "quest/a" to null, "other/c" to 30)
        graph.read(sum).total shouldBe 16
        tables.applied(sum) - applied shouldBe 2
    }

    test("a sum computes in full again when the change log forgot what changed since its last result") {
        val tables = TableBench()
        val sum = tables.sum("sum", CellTable)
        val graph = TrackedGraph(cells("a" to 1, "b" to 2, "c" to 3), GraphLimits(maxChanges = 1))
        graph.read(sum).total shouldBe 6
        graph.changeRows("a" to 10)
        graph.changeRows("b" to 20)
        val applied = tables.applied(sum)
        graph.read(sum).total shouldBe 33
        tables.applied(sum) - applied shouldBe 3
    }

    test("a sum over a derived table applies only the derived rows that changed") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val sum = tables.sum("sum", doubled)
        val graph = TrackedGraph(cells("a" to 1, "b" to 2, "c" to 3))
        graph.read(sum).total shouldBe 12
        val applied = tables.applied(sum)
        graph.changeRows("b" to 5)
        graph.read(sum).total shouldBe 18
        tables.applied(sum) - applied shouldBe 2
    }

    test(
        "after any row changes, every sum over a table and over a derived table equals a fresh computation, also in a fork read in any order with its base and after a merge",
    ) {
        val names = listOf("quest/a", "quest/b", "quest/x/c", "other/d")
        val prefixes = listOf(listOf(), listOf("quest"), listOf("quest", "x"), listOf("other"))
        checkAll(search(seed = 4_127_660_391L, short = 90, fullLength = 1_000), Arb.long()) { seed ->
            val random = Random(seed)
            val tables = TableBench()
            val odd = tables.each("odd", CellTable) { _, row -> row.takeIf { it % 2 == 1 } }
            val sums =
                prefixes.flatMapIndexed {
                    index,
                    prefix,
                    ->
                    listOf(tables.sum("cells$index", CellTable, prefix), tables.sum("odd$index", odd, prefix))
                }

            fun changes() = List(random.nextInt(1, 4)) { names.random(random) to random.nextInt(-1, 4).takeIf { it >= 0 } }

            fun totals(graph: TrackedGraph<Cells>) = sums.shuffled(random).associateWith { graph.read(it).total }

            fun fresh(graph: TrackedGraph<Cells>) = sums.associateWith { freshComputation(graph.cells, it).total }

            val graph =
                TrackedGraph(
                    cells(
                        *names
                            .filter {
                                random.nextBoolean()
                            }.map { it to random.nextInt(4) }
                            .toTypedArray(),
                    ),
                    GraphLimits(maxChanges = random.nextInt(1, 8)),
                )
            repeat(8) {
                if (random.nextBoolean()) totals(graph) shouldBe fresh(graph)
                graph.changeRows(*changes().toTypedArray())
            }
            if (random.nextBoolean()) totals(graph) shouldBe fresh(graph)
            val forked = graph.forkRows(*changes().toTypedArray())
            // The base and the fork read some of their sums in any order before the merge.
            repeat(4) {
                val reader = if (random.nextBoolean()) graph else forked
                val some = sums.filter { random.nextInt(3) == 0 }
                some.associateWith { reader.read(it).total } shouldBe some.associateWith { freshComputation(reader.cells, it).total }
            }
            totals(forked) shouldBe fresh(forked)
            totals(graph) shouldBe fresh(graph)
            graph.merge(forked) shouldBe true
            totals(graph) shouldBe fresh(graph)
        }
    }
}
