package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.Cells
import com.typewritermc.formula.testing.QueryBench
import com.typewritermc.formula.testing.TableBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.changeRows
import com.typewritermc.formula.testing.forkRows
import com.typewritermc.formula.testing.freshComputation
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.row
import com.typewritermc.testkit.search
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.long
import io.kotest.property.checkAll
import kotlin.random.Random

val InputTableTest by testSuite {
    test("a change of one row marks only that row's readers and reruns only them, at any number of rows") {
        listOf(10, 1_000).forEach { size ->
            val bench = QueryBench()
            val readers = List(size) { index -> bench.query("reader$index") { read(row("r/$index")) ?: 0 } }
            val graph = TrackedGraph(cells(*Array(size) { "r/$it" to it }))
            readers.forEach { graph.read(it) }
            val advance = GraphWork()
            graph.changeRows("r/5" to 50, work = advance)
            readers.map { graph.read(it) }[5] shouldBe 50
            advance.counts() shouldBe GraphWork.Counts(dirtied = 1)
            readers.sumOf { bench.runs(it) } shouldBe size + 1
        }
    }

    test("a reader of the keys under a prefix reruns when a row under it is added or removed, not when a value changes") {
        val bench = QueryBench()
        val quests = bench.query("quests") { read(Keys(CellTable, listOf("quest"))).sorted() }
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "other/c" to 3))
        graph.read(quests) shouldBe listOf("quest/a", "quest/b")
        graph.changeRows("quest/a" to 5)
        graph.changeRows("other/d" to 4)
        graph.read(quests) shouldBe listOf("quest/a", "quest/b")
        bench.runs(quests) shouldBe 1
        graph.changeRows("quest/c" to 1)
        graph.read(quests) shouldBe listOf("quest/a", "quest/b", "quest/c")
        graph.changeRows("quest/a" to null)
        graph.read(quests) shouldBe listOf("quest/b", "quest/c")
        bench.runs(quests) shouldBe 3
    }

    test("a reader of the rows under a prefix reruns when a row under it changes, not for a row outside it") {
        val bench = QueryBench()
        val total = bench.query("total") { read(Rows(CellTable, listOf("quest"))).values.sum() }
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "other/c" to 3))
        graph.read(total) shouldBe 3
        graph.changeRows("other/c" to 30)
        graph.read(total) shouldBe 3
        bench.runs(total) shouldBe 1
        graph.changeRows("quest/b" to 20)
        graph.read(total) shouldBe 21
        bench.runs(total) shouldBe 2
    }

    test("a reader that follows the rows under a prefix reruns when a row under it changes, not for a row outside it") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val bench = QueryBench()

        @OptIn(UntrackedEnvironment::class)
        val inputs =
            bench.query("inputs") {
                follow(CellTable, listOf("quest"))
                environment.filterKeys { it.startsWith("quest/") }.values.sum()
            }
        val derived = bench.query("derived") { follow(doubled, listOf("quest")) }
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "other/c" to 3))
        graph.read(inputs) shouldBe 3
        graph.read(derived)
        graph.changeRows("other/c" to 30)
        graph.read(inputs) shouldBe 3
        graph.read(derived)
        listOf(bench.runs(inputs), bench.runs(derived)) shouldBe listOf(1, 1)
        graph.changeRows("quest/b" to 20)
        graph.read(inputs) shouldBe 21
        graph.read(derived)
        listOf(bench.runs(inputs), bench.runs(derived)) shouldBe listOf(2, 2)
    }

    test("the change log lists the rows under a prefix that changed after a revision, with their values now") {
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "other/c" to 3))
        val start = graph.revision
        graph.changeRows("quest/a" to 5)
        val middle = graph.revision
        graph.changeRows("other/c" to 30, "quest/b" to null)
        val reads = graph.pin(GraphWork())
        reads.changes(CellTable, listOf("quest"), since = start) shouldBe mapOf("quest/a" to 5, "quest/b" to null)
        reads.changes(CellTable, listOf("quest"), since = middle)?.keys shouldBe setOf("quest/b")
        reads.changes(CellTable, since = middle)?.keys shouldBe setOf("quest/b", "other/c")
        reads.changes(CellTable, since = graph.revision)?.keys shouldBe emptySet()
    }

    test("the change log answers nothing for a revision older than what it keeps") {
        val graph = TrackedGraph(cells("quest/a" to 1), GraphLimits(maxChanges = 2))
        val start = graph.revision
        graph.changeRows("quest/a" to 2)
        graph.changeRows("quest/b" to 3)
        val middle = graph.revision
        graph.changeRows("quest/c" to 4)
        val reads = graph.pin(GraphWork())
        reads.changes(CellTable, since = start)?.keys.shouldBeNull()
        reads.changes(CellTable, since = middle)?.keys shouldBe setOf("quest/c")
    }

    test("a reset forgets the change log") {
        val graph = TrackedGraph(cells("quest/a" to 1))
        val start = graph.revision
        graph.changeRows("quest/a" to 2)
        graph.reset(cells("quest/a" to 2))
        graph
            .pin(GraphWork())
            .changes(CellTable, since = start)
            ?.keys
            .shouldBeNull()
        graph.pin(GraphWork()).changes(CellTable, since = graph.revision)?.keys shouldBe emptySet()
    }

    test("a fork lists the base's changes and its own, and the base only its own") {
        val graph = TrackedGraph(cells("quest/a" to 1))
        val start = graph.revision
        graph.changeRows("quest/a" to 2)
        val forked = graph.forkRows("quest/b" to 3)
        forked.pin(GraphWork()).changes(CellTable, since = start)?.keys shouldBe setOf("quest/a", "quest/b")
        graph.pin(GraphWork()).changes(CellTable, since = start)?.keys shouldBe setOf("quest/a")
    }

    test("a fork that adds a row reruns the readers of the keys under its prefix and reuses every other result") {
        val bench = QueryBench()
        val quests = bench.query("quests") { read(Keys(CellTable, listOf("quest"))).size }
        val others = bench.query("others") { read(Keys(CellTable, listOf("other"))).size }
        val graph = TrackedGraph(cells("quest/a" to 1, "other/c" to 3))
        graph.read(quests)
        graph.read(others)
        val forked = graph.forkRows("quest/b" to 2)
        forked.read(quests) shouldBe 2
        forked.read(others) shouldBe 1
        bench.runs(quests) shouldBe 2
        bench.runs(others) shouldBe 1
    }

    test("after any row changes, every reader of a row, of keys or of rows under a prefix equals a fresh computation, also in a fork") {
        val names = listOf("quest/a", "quest/b", "quest/x/c", "other/d")
        val parts: List<GraphKey<*>> =
            names.map { row(it) } +
                listOf(listOf(), listOf("quest"), listOf("quest", "x"), listOf("other")).flatMap { prefix ->
                    listOf(Keys(CellTable, prefix), Rows(CellTable, prefix))
                }
        checkAll(search(seed = 4_127_660_391L, short = 100, fullLength = 1_000), Arb.long()) { seed ->
            val random = Random(seed)
            val bench = QueryBench()
            val readers = parts.mapIndexed { index, part -> bench.query<Any?>("reader$index") { read(part) } }

            fun changes() = List(random.nextInt(1, 4)) { names.random(random) to random.nextInt(-1, 3).takeIf { it >= 0 } }

            fun outcomes(graph: TrackedGraph<Cells>) = readers.map { graph.read(it) }

            fun fresh(graph: TrackedGraph<Cells>) = readers.map { freshComputation(graph.cells, it) }

            val graph = TrackedGraph(cells(*names.filter { random.nextBoolean() }.map { it to random.nextInt(3) }.toTypedArray()))
            repeat(8) {
                outcomes(graph) shouldBe fresh(graph)
                graph.changeRows(*changes().toTypedArray())
            }
            val forked = graph.forkRows(*changes().toTypedArray())
            outcomes(forked) shouldBe fresh(forked)
            outcomes(graph) shouldBe fresh(graph)
        }
    }
}
