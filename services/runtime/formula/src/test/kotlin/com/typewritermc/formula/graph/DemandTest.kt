package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.Cell
import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.Cells
import com.typewritermc.formula.testing.DemandLog
import com.typewritermc.formula.testing.QueryBench
import com.typewritermc.formula.testing.TableBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.change
import com.typewritermc.formula.testing.changeRows
import com.typewritermc.formula.testing.forkWith
import com.typewritermc.formula.testing.freshComputation
import com.typewritermc.formula.testing.read
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

val DemandTest by testSuite {
    test("demand opens when an observer reaches a key and closes after its grace") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val demand = DemandLog()
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, listener = demand, time = time))
        val observer = graph.observe(onA)
        // A reader that never ran has reached nothing yet.
        demand.open.shouldBeEmpty()
        graph.read(onA)
        demand.open shouldBe setOf(Cell("a"))
        observer.close()
        time += 9.seconds
        graph.expire()
        demand.open shouldBe setOf(Cell("a"))
        time += 1.seconds
        graph.expire()
        demand.open.shouldBeEmpty()
    }

    test("an observed input is demanded at once, and an advance ends a grace as an expiry does") {
        val demand = DemandLog()
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, listener = demand, time = time))
        val observer = graph.observe(Cell("a"))
        demand.open shouldBe setOf(Cell("a"))
        observer.close()
        time += 10.seconds
        graph.change("b" to 1)
        demand.open.shouldBeEmpty()
    }

    test("a demanded key was told to the listener once its observer returns, also when another thread is telling it") {
        val telling = CountDownLatch(1)
        val release = CountDownLatch(1)
        val told = AtomicBoolean()
        val listener =
            DemandListener { _, _ ->
                telling.countDown()
                check(release.await(5, TimeUnit.SECONDS)) { "The test never let the listener go on." }
                told.set(true)
            }
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, listener = listener))
        val first = thread { graph.observe(Cell("a")) }
        check(telling.await(5, TimeUnit.SECONDS)) { "The listener was never told." }

        val toldAtReturn = AtomicBoolean()
        val second =
            thread {
                graph.observe(Cell("a"))
                toldAtReturn.set(told.get())
            }
        while (second.state != Thread.State.TERMINATED && second.state != Thread.State.BLOCKED) Thread.onSpinWait()
        release.countDown()
        listOf(first, second).forEach { it.join() }

        toldAtReturn.get() shouldBe true
    }

    test("demand follows what an observed reader reads now: a key it stops reading closes after its grace") {
        val bench = QueryBench()
        val picked = bench.query("picked") { if (read(Cell("switch")) == 1) read(Cell("b")) else read(Cell("a")) }
        val demand = DemandLog()
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1, "b" to 2), demand = GraphDemand(grace = 10.seconds, listener = demand, time = time))
        graph.observe(picked)
        graph.read(picked)
        demand.open shouldBe setOf(Cell("switch"), Cell("a"))
        graph.change("switch" to 1)
        graph.read(picked) shouldBe 2
        demand.open shouldBe setOf(Cell("switch"), Cell("a"), Cell("b"))
        time += 10.seconds
        graph.expire()
        demand.open shouldBe setOf(Cell("switch"), Cell("b"))
    }

    test("a key demanded again within its grace never closes, and two observers of one key keep it open until both end") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val demand = DemandLog()
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, listener = demand, time = time))
        val first = graph.observe(onA)
        val second = graph.observe(onA)
        graph.read(onA)
        first.close()
        time += 20.seconds
        graph.expire()
        demand.open shouldBe setOf(Cell("a"))
        second.close()
        time += 5.seconds
        graph.expire()
        graph.observe(onA)
        time += 20.seconds
        graph.expire()
        demand.open shouldBe setOf(Cell("a"))
        demand.closed.shouldBeEmpty()
        demand.opened shouldBe listOf(Cell("a"))
    }

    test("demand reaches through a derived table and an index to what their rows read, also rows that appear later") {
        val tables = TableBench()
        val bench = QueryBench()
        val scaled =
            tables.each("scaled", CellTable, covers = { key, _ -> key.startsWith("r/") }) { key, row ->
                row * (read(Cell("weight-$key")) ?: 1)
            }
        val byValue =
            tables.index(
                "byValue",
                CellTable,
            ) { key, row -> if (key.startsWith("r/")) mapOf("v/$row" to (read(Cell("tag")) ?: 0)) else emptyMap() }
        val total = bench.query("total") { read(scaled.rows(listOf("r"))).values.sum() }
        val tagged = bench.query("tagged") { read(byValue.row("v/1")).orEmpty().values.sum() }
        val demand = DemandLog()
        val graph =
            TrackedGraph(
                cells("r/1" to 1, "r/2" to 2),
                demand = GraphDemand(grace = 10.seconds, listener = demand, time = TestTimeSource()),
            )
        graph.observe(total)
        graph.observe(tagged)
        graph.read(total) shouldBe 3
        graph.read(tagged) shouldBe 0
        demand.open shouldContainAll setOf(Cell("weight-r/1"), Cell("weight-r/2"), Rows(CellTable, listOf("r")), Cell("tag"))
        demand.open shouldNotContain Cell("weight-r/3")
        graph.changeRows("r/3" to 3)
        graph.read(total) shouldBe 6
        demand.open shouldContainAll setOf(Cell("weight-r/3"), Row(CellTable, "r/3"))
    }

    test("a group of queries that read each other stops being demanded once nothing outside it demands it") {
        val bench = QueryBench()
        val links = bench.closableChain(3, Cell("closer"))
        val reader = bench.query("reader") { read(links[1]) }
        val demand = DemandLog()
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("closer" to 1), demand = GraphDemand(grace = 10.seconds, listener = demand, time = time))
        val observer = graph.observe(reader)
        graph.read(reader) shouldBe -1
        demand.open shouldBe setOf(Cell("closer"))
        observer.close()
        time += 10.seconds
        graph.expire()
        demand.open.shouldBeEmpty()
    }

    test("a reader that stops reading a group of queries that read each other ends the group's demand") {
        val bench = QueryBench()
        val links = bench.closableChain(3, Cell("closer"))
        val reader = bench.query("reader") { if (read(Cell("switch")) == 1) 0 else read(links[1]) }
        val demand = DemandLog()
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("closer" to 1), demand = GraphDemand(grace = 10.seconds, listener = demand, time = time))
        graph.observe(reader)
        graph.read(reader) shouldBe -1
        graph.change("switch" to 1)
        graph.read(reader) shouldBe 0
        time += 10.seconds
        graph.expire()
        demand.open shouldBe setOf(Cell("switch"))
    }

    test("an inline read answers what a stored read answers and changes no graph state") {
        val tables = TableBench()
        val bench = QueryBench()
        val scaled =
            tables.each("scaled", CellTable, covers = { key, _ -> key.startsWith("r/") }) { _, row ->
                row *
                    (read(Cell("factor")) ?: 1)
            }
        val byValue = tables.index("byValue", CellTable) { key, row -> if (key.startsWith("r/")) mapOf("v/$row" to 1) else emptyMap() }
        val inner = bench.query("inner") { read(scaled.rows(listOf("r"))).values.sum() + read(byValue.keys()).size }
        val outer = bench.query("outer") { read(inner) * 10 }
        val demand = DemandLog()
        val start = cells("r/1" to 1, "r/2" to 2, "factor" to 2)
        val graph = TrackedGraph(start, demand = GraphDemand(grace = 10.seconds, listener = demand, time = TestTimeSource()))
        graph.observe(outer)
        val expected = freshComputation(start, outer)
        val derived = tables.derived(scaled).size
        val filed = tables.filed(byValue).size
        graph.inline(GraphWork()).read(outer) shouldBe expected
        bench.runs(outer) shouldBe 2
        demand.open.shouldBeEmpty()
        // Nothing was stored: the first stored read computes everything again, its tables included.
        graph.read(outer)
        bench.runs(outer) shouldBe 3
        bench.runs(inner) shouldBe 3
        tables.derived(scaled).size shouldBe derived * 3
        tables.filed(byValue).size shouldBe filed * 3
        // A current stored result is read as it is.
        graph.inline(GraphWork()).read(outer)
        bench.runs(outer) shouldBe 3
        // After an advance, an inline read answers the new revision and still stores nothing.
        graph.changeRows("r/3" to 3)
        val changed = freshComputation(graph.cells, outer)
        graph.inline(GraphWork()).read(outer) shouldBe changed
        val runs = bench.runs(outer)
        graph.read(outer)
        bench.runs(outer) shouldBe runs + 1
    }

    test("an inline read after an advance answers a reader of an index with what a fresh graph answers") {
        val tables = TableBench()
        val bench = QueryBench()
        val byValue = tables.index("byValue", CellTable) { key, row -> if (key.startsWith("r/")) mapOf("v/$row" to 1) else emptyMap() }
        val filed = bench.query("filed") { read(byValue.keys()).size }
        val graph = TrackedGraph(cells("r/1" to 1, "r/2" to 2))
        graph.read(filed) shouldBe 2
        graph.changeRows("r/3" to 3)

        graph.inline(GraphWork()).read(filed) shouldBe freshComputation(graph.cells, filed)
    }

    test("a listener that changes the demand gets that change after its call returns, never inside it") {
        val demand = DemandLog()
        val calls = AtomicInteger()
        val overlapped = AtomicBoolean()
        lateinit var graph: TrackedGraph<Cells>
        graph =
            TrackedGraph(
                cells("a" to 1),
                demand =
                    GraphDemand(
                        grace = 10.seconds,
                        listener = { opened, closed ->
                            if (calls.incrementAndGet() > 1) overlapped.set(true)
                            demand.changed(opened, closed)
                            if (Cell("a") in opened) graph.observe(Cell("b"))
                            calls.decrementAndGet()
                        },
                        time = TestTimeSource(),
                    ),
            )
        graph.observe(Cell("a"))
        overlapped.get() shouldBe false
        demand.open shouldBe setOf(Cell("a"), Cell("b"))
    }

    test("a forgetting graph forgets the results a merged fork computed once nothing demands them") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, forgets = true, time = time))
        val fork = graph.forkWith("b" to 1)
        fork.read(onA)
        graph.merge(fork) shouldBe true
        graph.read(onA)
        bench.runs(onA) shouldBe 1
        time += 10.seconds
        graph.expire()
        graph.read(onA)
        bench.runs(onA) shouldBe 2
    }

    test("a forgetting graph forgets a result once its demand ended and its grace passed, and computes it on the next read") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, forgets = true, time = time))
        val observer = graph.observe(onA)
        graph.read(onA)
        time += 20.seconds
        graph.change("b" to 1)
        graph.read(onA)
        bench.runs(onA) shouldBe 1
        observer.close()
        time += 9.seconds
        graph.expire()
        graph.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 1
        time += 1.seconds
        graph.expire()
        graph.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 2
    }

    test("a forgetting graph forgets a result nobody demanded once its grace passed") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, forgets = true, time = time))
        graph.read(onA)
        time += 10.seconds
        graph.expire()
        graph.read(onA)
        bench.runs(onA) shouldBe 2
    }

    test("a graph not built to forget keeps every result, demanded or not") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, time = time))
        graph.observe(onA).close()
        graph.read(onA)
        time += 60.seconds
        graph.expire()
        graph.read(onA)
        bench.runs(onA) shouldBe 1
    }

    test("a kept reader of a forgotten result answers what a fresh graph answers once the result's inputs change") {
        val bench = QueryBench()
        val inner = bench.query("inner") { read(Cell("a")) ?: 0 }
        val outer = bench.query("outer") { read(inner) + 1 }
        val time = TestTimeSource()
        val graph = TrackedGraph(cells("a" to 1), demand = GraphDemand(grace = 10.seconds, forgets = true, time = time))
        graph.read(inner)
        time += 5.seconds
        graph.read(outer)
        time += 5.seconds
        // inner's grace ended, outer's did not.
        graph.expire()
        graph.change("a" to 2)
        graph.read(outer) shouldBe 3
        bench.runs(inner) shouldBe 2
    }
}
