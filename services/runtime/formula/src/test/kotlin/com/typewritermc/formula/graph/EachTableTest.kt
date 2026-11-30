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
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.PropTestConfig
import io.kotest.property.arbitrary.long
import io.kotest.property.checkAll
import kotlin.random.Random

val EachTableTest by testSuite {
    test("a change of one source row derives only that row again, and reruns only its readers, at any number of rows") {
        listOf(10, 1_000).forEach { size ->
            val tables = TableBench()
            val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
            val queries = QueryBench()
            val readers = List(size) { index -> queries.query("reader$index") { read(doubled.row("r/$index")) } }
            val keys = queries.query("keys") { read(doubled.keys()).size }
            val graph = TrackedGraph(cells(*Array(size) { "r/$it" to it }))
            readers.forEach { graph.read(it) }
            graph.read(keys) shouldBe size
            val derivedBefore = tables.derived(doubled).size
            graph.changeRows("r/5" to 50)
            readers.map { graph.read(it) }[5] shouldBe 100
            graph.read(keys) shouldBe size
            tables.derived(doubled).drop(derivedBefore) shouldBe listOf("r/5")
            readers.sumOf { queries.runs(it) } shouldBe size + 1
            queries.runs(keys) shouldBe 1
        }
    }

    test("a source row a table does not cover costs the graph no result, and becomes a row once a change covers it") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable, covers = { _, row -> row > 0 }) { _, row -> row * 2 }
        val graph = TrackedGraph(cells("r/a" to 1, "r/b" to 0, "r/c" to 0))
        val work = GraphWork(listKeys = true)

        graph.pin(work).read(doubled.rows()) shouldBe mapOf("r/a" to 2)
        work.recomputed().filterIsInstance<RowOf<*, *, *, *>>().map { it.key } shouldBe listOf("r/a")
        graph.read(doubled.row("r/c")) shouldBe null

        graph.changeRows("r/b" to 5, "r/a" to 0)
        graph.read(doubled.rows()) shouldBe mapOf("r/b" to 10)
    }

    test("a read of the rows under one prefix looks at the rows under it, not at every row of the table") {
        val perRead =
            listOf(100, 1_000).map { size ->
                val tables = TableBench()
                val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
                val graph = TrackedGraph(cells(*Array(size) { "g$it/x" to it }))
                graph.read(doubled.keys())
                val before = tables.pathsAsked(doubled)
                (0 until size).forEach { graph.read(doubled.rows(listOf("g$it"))) shouldBe mapOf("g$it/x" to it * 2) }
                (tables.pathsAsked(doubled) - before) / size
            }

        perRead[1] shouldBe perRead[0]
    }

    test("a reader of the derived keys under a prefix reruns when a derived row appears or goes, also when only the derive drops it") {
        val tables = TableBench()
        val positive = tables.each("positive", CellTable) { _, row -> row.takeIf { it > 0 } }
        val queries = QueryBench()
        val quests = queries.query("quests") { read(positive.keys(listOf("quest"))).sorted() }
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "other/c" to 3))
        graph.read(quests) shouldBe listOf("quest/a", "quest/b")
        graph.changeRows("quest/a" to 5)
        graph.changeRows("other/c" to 0)
        graph.read(quests) shouldBe listOf("quest/a", "quest/b")
        queries.runs(quests) shouldBe 1
        graph.changeRows("quest/a" to 0)
        graph.read(quests) shouldBe listOf("quest/b")
        graph.changeRows("quest/c" to 1)
        graph.read(quests) shouldBe listOf("quest/b", "quest/c")
        queries.runs(quests) shouldBe 3
    }

    test("a derived row that reads more than its source row is derived again when that changes, and readers of its table see it") {
        val tables = TableBench()
        val boosted = tables.each("boosted", CellTable) { _, value -> value + (read(row("boost/x")) ?: 0) }
        val queries = QueryBench()
        val total = queries.query("total") { read(boosted.rows(listOf("quest"))).values.sum() }
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "boost/x" to 0))
        graph.read(total) shouldBe 3
        graph.changeRows("boost/x" to 10)
        graph.read(total) shouldBe 23
        queries.runs(total) shouldBe 2
    }

    test("a table derived from a derived table follows a new source row, deriving only it, at any number of rows") {
        listOf(10, 1_000).forEach { size ->
            val tables = TableBench()
            val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
            val shifted = tables.each("shifted", doubled) { _, row -> row + 1 }
            val queries = QueryBench()
            val keys = queries.query("keys") { read(shifted.keys()).size }
            val graph = TrackedGraph(cells(*Array(size) { "r/$it" to it }))
            graph.read(keys) shouldBe size
            val (doubledBefore, shiftedBefore) = tables.derived(doubled).size to tables.derived(shifted).size
            graph.changeRows("r/new" to 7)
            graph.read(keys) shouldBe size + 1
            graph.read(shifted.row("r/new")) shouldBe 15
            tables.derived(doubled).drop(doubledBefore) shouldBe listOf("r/new")
            tables.derived(shifted).drop(shiftedBefore) shouldBe listOf("r/new")
        }
    }

    test("a table derived from an empty source follows the first row that appears") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val graph = TrackedGraph(cells())
        graph.read(doubled.rows()) shouldBe emptyMap()
        graph.changeRows("quest/a" to 1)
        graph.read(doubled.rows()) shouldBe mapOf("quest/a" to 2)
    }

    test("the changes of a derived table list the rows under a prefix it changed after a revision, with their values now") {
        val tables = TableBench()
        val positive = tables.each("positive", CellTable) { _, row -> row.takeIf { it > 0 } }
        val graph = TrackedGraph(cells("quest/a" to 1, "quest/b" to 2, "other/c" to 3))
        graph.read(positive.keys())
        val start = graph.revision
        graph.changeRows("quest/a" to 4, "quest/b" to 0, "other/c" to 5)
        val reads = graph.pin(GraphWork())
        reads.changes(positive, listOf("quest"), since = start) shouldBe mapOf("quest/a" to 4, "quest/b" to null)
        reads.changes(positive, since = graph.revision) shouldBe emptyMap()
    }

    test("a fork derives what its overlay reaches, leaves the base as it was, and a merge keeps what the fork derived") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val queries = QueryBench()
        val quests = queries.query("quests") { read(doubled.rows(listOf("quest"))) }
        val others = queries.query("others") { read(doubled.rows(listOf("other"))) }
        val graph = TrackedGraph(cells("quest/a" to 1, "other/c" to 3))
        graph.read(quests)
        graph.read(others)
        val forked = graph.forkRows("quest/b" to 2)
        forked.read(quests) shouldBe mapOf("quest/a" to 2, "quest/b" to 4)
        forked.read(others) shouldBe mapOf("other/c" to 6)
        graph.read(quests) shouldBe mapOf("quest/a" to 2)
        val derived = tables.derived(doubled).size
        graph.merge(forked) shouldBe true
        graph.read(quests) shouldBe mapOf("quest/a" to 2, "quest/b" to 4)
        tables.derived(doubled).size shouldBe derived
        queries.runs(quests) shouldBe 2
        queries.runs(others) shouldBe 1
    }

    test("a fork reads a derived table its base first derives after the fork was made at the fork's rows, and a merge keeps them") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val graph = TrackedGraph(cells("quest/a" to 1))
        val forked = graph.forkRows("quest/a" to 5)
        graph.read(doubled.rows()) shouldBe mapOf("quest/a" to 2)

        forked.read(doubled.rows()) shouldBe mapOf("quest/a" to 10)
        graph.merge(forked) shouldBe true
        graph.read(doubled.rows()) shouldBe mapOf("quest/a" to 10)
    }

    test(
        "after any row changes, every part of a derived table and of one derived from it equals a fresh computation, also in a fork read in any order with its base and after a merge",
    ) {
        val names = listOf("quest/a", "quest/b", "quest/x/c", "other/d", "boost/x")
        val prefixes = listOf(listOf(), listOf("quest"), listOf("quest", "x"), listOf("other"))
        checkAll(PropTestConfig(seed = 4_127_660_391L, iterations = 300), Arb.long()) { seed ->
            val random = Random(seed)
            val tables = TableBench()
            val kept = tables.each("kept", CellTable) { _, value -> (value + (read(row("boost/x")) ?: 0)).takeIf { it % 3 != 0 } }
            val shifted = tables.each("shifted", kept) { _, row -> row * 2 }
            val parts: List<GraphKey<*>> =
                listOf(kept, shifted).flatMap { table ->
                    names.map { table.row(it) } + prefixes.flatMap { listOf(table.keys(it), table.rows(it)) }
                }
            val queries = QueryBench()
            val readers = parts.mapIndexed { index, part -> queries.query<Any?>("reader$index") { read(part) } }

            fun changes() = List(random.nextInt(1, 4)) { names.random(random) to random.nextInt(-1, 4).takeIf { it >= 0 } }

            fun outcomes(graph: TrackedGraph<Cells>) = readers.shuffled(random).associateWith { graph.read(it) }

            fun fresh(graph: TrackedGraph<Cells>) = readers.associateWith { freshComputation(graph.cells, it) }

            val graph = TrackedGraph(cells(*names.filter { random.nextBoolean() }.map { it to random.nextInt(4) }.toTypedArray()))
            repeat(8) {
                if (random.nextBoolean()) outcomes(graph) shouldBe fresh(graph)
                graph.changeRows(*changes().toTypedArray())
            }
            val forked = graph.forkRows(*changes().toTypedArray())
            // The base and the fork read some of their parts in any order before the merge.
            repeat(4) {
                val reader = if (random.nextBoolean()) graph else forked
                val some = readers.filter { random.nextInt(3) == 0 }
                some.associateWith { reader.read(it) } shouldBe some.associateWith { freshComputation(reader.cells, it) }
            }
            outcomes(forked) shouldBe fresh(forked)
            outcomes(graph) shouldBe fresh(graph)
            graph.merge(forked) shouldBe true
            outcomes(graph) shouldBe fresh(graph)
            graph.changeRows(*changes().toTypedArray())
            outcomes(graph) shouldBe fresh(graph)
        }
    }
}
