package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.Cells
import com.typewritermc.formula.testing.TableBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.changeRows
import com.typewritermc.formula.testing.forkRows
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe

val WatchTest by testSuite {
    test("a watch reports every row first, then only the rows that changed, deriving only those, at any number of rows") {
        listOf(10, 1_000).forEach { size ->
            val tables = TableBench()
            val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
            val watch = Watch(doubled)
            val graph = TrackedGraph(cells(*Array(size) { "r/$it" to it }))
            (watch.poll(graph.pin(GraphWork())) as WatchReport.Whole).rows.size shouldBe size
            val derived = tables.derived(doubled).size
            graph.changeRows("r/5" to 50, "r/new" to 1)
            graph.changeRows("r/7" to null)
            watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Changed(mapOf("r/5" to 100, "r/new" to 2, "r/7" to null))
            // A row whose source row went needs no derive.
            tables.derived(doubled).drop(derived).sorted() shouldBe listOf("r/5", "r/new")
        }
    }

    test("a watch names the rows its next poll could report without deriving any, also before its first poll") {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val watch = Watch(doubled)
        val graph = TrackedGraph(cells("r/1" to 1, "r/2" to 2, "r/3" to 3))
        watch.candidates(graph.pin(GraphWork())) shouldBe WatchCandidates(setOf("r/1", "r/2", "r/3"), whole = true)
        tables.derived(doubled) shouldBe emptyList()
        watch.poll(graph.pin(GraphWork()))
        val derived = tables.derived(doubled).size
        graph.changeRows("r/2" to 20, "r/new" to 1)
        watch.candidates(graph.pin(GraphWork())) shouldBe WatchCandidates(setOf("r/2", "r/new"), whole = false)
        tables.derived(doubled).size shouldBe derived
        watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Changed(mapOf("r/2" to 40, "r/new" to 2))
    }

    test("a watch names a row an index change reaches before anything read the new revision, after an advance or a merge") {
        listOf<(TrackedGraph<Cells>) -> Unit>(
            { graph -> graph.changeRows("r/b" to 1) },
            { graph -> graph.merge(graph.forkRows("r/b" to 1)) shouldBe true },
        ).forEach { change ->
            val tables = TableBench()
            val byValue = tables.index("byValue", CellTable) { key, row -> if (key.startsWith("r/")) mapOf("v/$row" to 1) else emptyMap() }
            val alike =
                tables.each("alike", CellTable, covers = { key, _ -> key.startsWith("s/") }) { _, row ->
                    read(byValue.row("v/$row"))?.size
                }
            val watch = Watch(alike)
            val graph = TrackedGraph(cells("r/a" to 1, "r/b" to 2, "s/x" to 1))
            watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Whole(mapOf("s/x" to 1))
            change(graph)
            watch.candidates(graph.pin(GraphWork())).keys shouldContain "s/x"
            watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Changed(mapOf("s/x" to 2))
        }
    }

    test("a report the poller did not take is reported again with what changed since, and a taken one is not") {
        val watch = Watch(CellTable)
        val graph = TrackedGraph(cells("a" to 1))
        watch.poll(graph.pin(GraphWork())) { true }
        graph.changeRows("b" to 2)
        watch.poll(graph.pin(GraphWork())) { false }
        graph.changeRows("c" to 3)
        var taken: WatchReport<String, Int>? = null
        watch.poll(graph.pin(GraphWork())) { report ->
            taken = report
            true
        }
        taken shouldBe WatchReport.Changed(mapOf("b" to 2, "c" to 3))
        watch.poll(graph.pin(GraphWork())) { report ->
            taken = report
            true
        }
        taken shouldBe WatchReport.Changed(emptyMap())
    }

    test("a watch reports nothing when nothing under its prefix changed") {
        val watch = Watch(CellTable, listOf("quest"))
        val graph = TrackedGraph(cells("quest/a" to 1, "other/b" to 2))
        watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Whole(mapOf("quest/a" to 1))
        graph.changeRows("other/b" to 3)
        watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Changed(emptyMap())
    }

    test("a watch reports every row again once the graph no longer knows what changed since its last poll") {
        val watch = Watch(CellTable)
        val graph = TrackedGraph(cells("a" to 1), GraphLimits(maxChanges = 1))
        watch.poll(graph.pin(GraphWork()))
        graph.changeRows("b" to 2)
        graph.changeRows("c" to 3)
        watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Whole(mapOf("a" to 1, "b" to 2, "c" to 3))
        graph.reset(cells("a" to 1))
        watch.poll(graph.pin(GraphWork())) shouldBe WatchReport.Whole(mapOf("a" to 1))
    }

    test("a watch polled on a fork reports what changed in its base since the last poll and what the fork changes") {
        val watch = Watch(CellTable)
        val graph = TrackedGraph(cells("a" to 1))
        watch.poll(graph.pin(GraphWork()))
        graph.changeRows("b" to 2)
        watch.poll(graph.forkRows("c" to 3).pin(GraphWork())) shouldBe WatchReport.Changed(mapOf("b" to 2, "c" to 3))
    }
}
