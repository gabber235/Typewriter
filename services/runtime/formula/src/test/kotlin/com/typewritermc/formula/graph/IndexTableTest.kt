package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.QueryBench
import com.typewritermc.formula.testing.TableBench
import com.typewritermc.formula.testing.agreesWithFreshComputation
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.changeRows
import com.typewritermc.formula.testing.forkRows
import com.typewritermc.formula.testing.read
import com.typewritermc.testkit.search
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.property.Arb
import io.kotest.property.arbitrary.long
import io.kotest.property.checkAll
import kotlin.random.Random

// A test scope ends each test after a minute, which is too short for a busy machine that records what a test runs.
val IndexTableTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a reader of an index row reruns when a source row starts or stops filing under its key, also a key nothing filed under before") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val queries = QueryBench()
        val three = queries.query("three") { read(byValue.row("n3")) }
        val five = queries.query("five") { read(byValue.row("n5")) }
        val graph = TrackedGraph(cells("el/1" to 3, "el/2" to 4))
        graph.read(three) shouldBe mapOf("el/1" to 3)
        graph.read(five) shouldBe null
        graph.changeRows("el/2" to 5)
        graph.read(three) shouldBe mapOf("el/1" to 3)
        graph.read(five) shouldBe mapOf("el/2" to 5)
        graph.changeRows("el/1" to 5)
        graph.read(three) shouldBe null
        graph.read(five) shouldBe mapOf("el/1" to 5, "el/2" to 5)
        queries.runs(three) shouldBe 2
        queries.runs(five) shouldBe 3
    }

    test(
        "a change of one source row files only that row again, and reruns only the readers of the keys it touched, at any number of rows",
    ) {
        listOf(10, 1_000).forEach { size ->
            val tables = TableBench()
            val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
            val queries = QueryBench()
            val readers = List(size) { index -> queries.query("reader$index") { read(byValue.row("n$index")) } }
            val graph = TrackedGraph(cells(*Array(size) { "el/$it" to it }))
            readers.forEach { graph.read(it) }
            val filed = tables.filed(byValue).size
            graph.changeRows("el/5" to 6)
            readers.map { graph.read(it) }.take(7).drop(5) shouldBe listOf(null, mapOf("el/5" to 6, "el/6" to 6))
            tables.filed(byValue).drop(filed) shouldBe listOf("el/5")
            readers.sumOf { queries.runs(it) } shouldBe size + 2
        }
    }

    test("an index over an index, and a table derived from an index, follow a source row that files under a new key") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val bySize = tables.index("bySize", byValue) { name, filed -> mapOf("size${filed.size}" to name.length) }
        val counted = tables.each("counted", byValue) { _, filed -> filed.size }
        val graph = TrackedGraph(cells("el/1" to 3, "el/2" to 3))
        graph.read(bySize.keys()) shouldBe setOf("size2")
        graph.read(counted.rows()) shouldBe mapOf("n3" to 2)
        graph.changeRows("el/2" to 4)
        graph.read(bySize.row("size1")) shouldBe mapOf("n3" to 2, "n4" to 2)
        graph.read(bySize.keys()) shouldBe setOf("size1")
        graph.read(counted.rows()) shouldBe mapOf("n3" to 1, "n4" to 1)
    }

    test("an index row that reads an index fails, since an index resolves before anything reads it") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val reading = tables.index("reading", CellTable) { key, _ -> mapOf(key to (read(byValue.row("n1"))?.size ?: 0)) }
        val graph = TrackedGraph(cells("el/1" to 1))
        shouldThrow<IllegalStateException> { graph.read(reading.keys()) }
    }

    test("an index row that reuses a result which read an index fails too, even when that result was read before") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val queries = QueryBench()
        val ones = queries.query("ones") { read(byValue.row("n1"))?.size ?: 0 }
        val reusing = tables.index("reusing", CellTable) { key, _ -> mapOf(key to read(ones)) }
        val graph = TrackedGraph(cells("el/1" to 1))
        graph.read(ones) shouldBe 1
        shouldThrow<IllegalStateException> { graph.read(reusing.keys()) }
    }

    test("the changes of an index list the keys under a prefix it changed after a revision, with their rows now") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val graph = TrackedGraph(cells("el/1" to 3, "el/2" to 4))
        graph.read(byValue.keys())
        val start = graph.revision
        graph.changeRows("el/1" to 4)
        graph.pin(GraphWork()).changes(byValue, since = start) shouldBe mapOf("n3" to null, "n4" to mapOf("el/1" to 4, "el/2" to 4))
    }

    test("a fork files what its overlay changes, leaves the base as it was, and a merge keeps what the fork filed") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val queries = QueryBench()
        val three = queries.query("three") { read(byValue.row("n3")) }
        val four = queries.query("four") { read(byValue.row("n4")) }
        val graph = TrackedGraph(cells("el/1" to 3, "el/2" to 4))
        graph.read(three)
        graph.read(four)
        val forked = graph.forkRows("el/2" to 3)
        forked.read(three) shouldBe mapOf("el/1" to 3, "el/2" to 3)
        forked.read(four) shouldBe null
        graph.read(three) shouldBe mapOf("el/1" to 3)
        val filed = tables.filed(byValue).size
        graph.merge(forked) shouldBe true
        graph.read(three) shouldBe mapOf("el/1" to 3, "el/2" to 3)
        graph.read(four) shouldBe null
        tables.filed(byValue).size shouldBe filed
        queries.runs(three) shouldBe 2
        queries.runs(four) shouldBe 2
    }

    test("a fork keeps the base's result it read although the base computes it again after the fork was made") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val queries = QueryBench()
        val three = queries.query("three") { read(byValue.row("n3")) }
        val graph = TrackedGraph(cells("el/1" to 3))
        graph.read(three)
        graph.changeRows("el/1" to 4)
        val forked = graph.forkRows("el/1" to 3)
        forked.read(three) shouldBe mapOf("el/1" to 3)
        graph.read(three) shouldBe null
        forked.read(three) shouldBe mapOf("el/1" to 3)
    }

    test("a merge keeps the fork's rows of a table over an index that its base derived again after the fork was made") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val counted = tables.each("counted", byValue) { _, filed -> filed.values.sum() }
        val queries = QueryBench()
        val all = queries.query("all") { read(counted.rows()) }
        val keys = queries.query("keys") { read(counted.keys()) }
        val graph = TrackedGraph(cells("el/1" to 3))
        graph.read(all)
        graph.changeRows("el/1" to 4)
        val forked = graph.forkRows("el/1" to 3)
        forked.read(all) shouldBe mapOf("n3" to 3)
        // A read the base never made derives the table in the fork, which keeps the rows it found.
        forked.read(keys) shouldBe setOf("n3")
        graph.read(all) shouldBe mapOf("n4" to 4)
        graph.merge(forked) shouldBe true
        graph.read(all) shouldBe mapOf("n3" to 3)
    }

    test(
        "after any row changes, every part of an index, of an index over it and of a table derived from it equals a fresh computation, also in a fork read in any order with its base and after a merge",
    ) {
        val names = listOf("quest/a", "quest/b", "quest/x/c", "other/d")
        val prefixes = listOf(listOf(), listOf("n1"), listOf("n2"))
        checkAll(search(seed = 4_127_660_391L, short = 10, fullLength = 1_000), Arb.long()) { seed ->
            val random = Random(seed)
            val tables = TableBench()
            // A row files under its value and, when it sits under quest, under its value plus one too.
            val byValue =
                tables.index("byValue", CellTable) { key, row ->
                    if (key.startsWith("quest")) mapOf("n$row" to row, "n${row + 1}" to row) else mapOf("n$row" to row)
                }
            val bySize = tables.index("bySize", byValue) { name, filed -> mapOf("n${filed.size}" to name.length) }
            val counted = tables.each("counted", byValue) { _, filed -> filed.values.sum().takeIf { it > 0 } }
            val keys = (0..5).map { "n$it" }
            val parts: List<GraphKey<*>> =
                listOf(byValue, bySize).flatMap { index ->
                    keys.map { index.row(it) } +
                        prefixes.flatMap { listOf(index.keys(it), index.rows(it)) }
                } +
                    keys.map { counted.row(it) } + listOf(counted.keys(), counted.rows())
            agreesWithFreshComputation(random, names, parts)
        }
    }

    test("a fork that first reads after its base moved sees an index change through a row its base derived otherwise since") {
        val tables = TableBench()
        val byValue = tables.index("byValue", CellTable) { key, row -> if (key.startsWith("el")) mapOf("n$row" to row) else emptyMap() }
        // A row of s reads how many rows file under n1, but only while its own value is not 0.
        val sized =
            tables.each("sized", CellTable, covers = { key, _ -> key.startsWith("s") }) { _, row ->
                if (row ==
                    0
                ) {
                    0
                } else {
                    read(byValue.row("n1"))?.size ?: 0
                }
            }
        val base = TrackedGraph(cells("s/a" to 1, "el/1" to 1))
        base.read(sized.rows()) shouldBe mapOf("s/a" to 1)
        val forked = base.forkRows("el/2" to 1)
        // The base derives s/a again after the fork was made, from a value that reads no index row.
        base.changeRows("s/a" to 0)
        base.read(sized.rows()) shouldBe mapOf("s/a" to 0)
        forked.read(sized.rows()) shouldBe mapOf("s/a" to 2)
    }
}
