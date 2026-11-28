package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.Cell
import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.Cells
import com.typewritermc.formula.testing.Doubled
import com.typewritermc.formula.testing.Gate
import com.typewritermc.formula.testing.ProbeFailure
import com.typewritermc.formula.testing.QueryBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.change
import com.typewritermc.formula.testing.forkWith
import com.typewritermc.formula.testing.freshComputation
import com.typewritermc.formula.testing.heldOnFirstRun
import com.typewritermc.formula.testing.onThread
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.readOr
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.longs.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import io.kotest.matchers.types.shouldBeSameInstanceAs
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.TimeUnit

val TrackedGraphTest by testSuite {
    test("a query computes from an input") {
        val bench = QueryBench()
        val doubled = bench.query("doubled") { (read(Cell("a")) ?: 0) * 2 }
        TrackedGraph(cells("a" to 21)).read(doubled) shouldBe 42
    }

    test("a second read at one revision does not rerun") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val graph = TrackedGraph(cells("a" to 1))
        graph.read(onA)
        graph.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 1
    }

    test("changing an input reruns its readers and no one else") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val onB = bench.query("onB") { read(Cell("b")) }
        val graph = TrackedGraph(cells("a" to 1, "b" to 1))
        graph.read(onA)
        graph.read(onB)
        graph.change("a" to 2)
        graph.read(onA) shouldBe 2
        graph.read(onB) shouldBe 1
        bench.runs(onA) shouldBe 2
        bench.runs(onB) shouldBe 1
    }

    test("setting an input to an equal value reruns nothing") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val graph = TrackedGraph(cells("a" to 1))
        graph.read(onA)
        graph.change("a" to 1)
        graph.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 1
    }

    test("a rerun with an equal result stops propagation") {
        val bench = QueryBench()
        val parity = bench.query("parity") { (read(Cell("a")) ?: 0) % 2 }
        val topParity = bench.query("topParity") { if (read(parity) == 0) "even" else "odd" }
        val graph = TrackedGraph(cells("a" to 2))
        graph.read(topParity)
        graph.change("a" to 4)
        graph.read(topParity) shouldBe "even"
        bench.runs(parity) shouldBe 2
        bench.runs(topParity) shouldBe 1
    }

    test("a query that stopped reading an input no longer reruns on it") {
        val bench = QueryBench()
        val chosen = bench.query("chosen") { if (read(Cell("useA")) == 1) read(Cell("a")) else read(Cell("b")) }
        val graph = TrackedGraph(cells("useA" to 1, "a" to 1, "b" to 2))
        graph.read(chosen)
        graph.change("useA" to 0)
        graph.read(chosen) shouldBe 2
        graph.change("a" to 5)
        graph.read(chosen) shouldBe 2
        bench.runs(chosen) shouldBe 2
    }

    test("a reader of a missing input reruns when it appears") {
        val bench = QueryBench()
        val onC = bench.query("onC") { read(Cell("c")) ?: 0 }
        val graph = TrackedGraph(cells())
        graph.read(onC) shouldBe 0
        graph.change("c" to 3)
        graph.read(onC) shouldBe 3
    }

    test("a pinned read throws once a newer revision exists") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val graph = TrackedGraph(cells("a" to 1))
        val pinned = graph.pin(GraphWork())
        graph.change("a" to 2)
        shouldThrow<StaleRevision> { pinned.read(onA) }
        shouldThrow<StaleRevision> { pinned.read(Cell("a")) }
    }

    test("a run overtaken by a new revision leaves no result behind") {
        val bench = QueryBench()
        val gate = Gate()
        val held = bench.heldOnFirstRun("held", gate)
        val graph = TrackedGraph(cells("a" to 1))
        var outcome: Result<Int>? = null
        val reader = Thread { outcome = runCatching { graph.read(held) } }
        reader.start()
        gate.awaitHeld()
        graph.change("a" to 2)
        graph.read(held) shouldBe 2
        gate.open()
        reader.join()
        checkNotNull(outcome).exceptionOrNull().shouldBeInstanceOf<StaleRevision>()
        graph.read(held) shouldBe 2
        bench.runs(held) shouldBe 2
    }

    test("a read of a query another thread is computing at the same revision waits for that result instead of computing it again") {
        val bench = QueryBench()
        val gate = Gate()
        val held = bench.heldOnFirstRun("held", gate)
        val second = CountDownLatch(1)
        val waiter =
            bench.query("waiter") {
                second.countDown()
                read(held)
            }
        val graph = TrackedGraph(cells("a" to 1))
        var first: Result<Int>? = null
        var waited: Result<Int>? = null
        val computing = Thread { first = runCatching { graph.read(held) } }
        computing.start()
        gate.awaitHeld()
        val reading = Thread { waited = runCatching { graph.read(waiter) } }
        reading.start()
        second.await(10, TimeUnit.SECONDS) shouldBe true
        // A read that computed the query itself would be done long before this; one that waits is still waiting.
        reading.join(500)
        reading.isAlive shouldBe true
        gate.open()
        computing.join()
        reading.join()
        checkNotNull(first).getOrThrow() shouldBe 1
        checkNotNull(waited).getOrThrow() shouldBe 1
        bench.runs(held) shouldBe 1
    }

    test("a cycle closed across two threads, each computing one member, is reported as a cycle and never deadlocks") {
        val bench = QueryBench()
        // Both first runs start before either reads the other, so each member is being computed when the other reads it.
        val started = CyclicBarrier(2)
        lateinit var first: Query<Cells, Int>
        lateinit var second: Query<Cells, Int>
        first =
            bench.query("first") {
                if (bench.runs(first) == 1) started.await(10, TimeUnit.SECONDS)
                read(second)
            }
        second =
            bench.query("second") {
                if (bench.runs(second) == 1) started.await(10, TimeUnit.SECONDS)
                read(first)
            }
        val graph = TrackedGraph(cells())
        var fromFirst: Result<Int>? = null
        var fromSecond: Result<Int>? = null
        val one = Thread { fromFirst = runCatching { graph.read(first) } }
        val other = Thread { fromSecond = runCatching { graph.read(second) } }
        one.start()
        other.start()
        one.join(10_000)
        other.join(10_000)
        one.isAlive shouldBe false
        other.isAlive shouldBe false
        listOf(fromFirst, fromSecond).forEach { outcome ->
            checkNotNull(outcome).exceptionOrNull().shouldBeInstanceOf<QueryCycle>().members shouldContainExactlyInAnyOrder
                listOf(first, second)
        }
    }

    test("a throwing query is not memoized, and the next read tries again") {
        val bench = QueryBench()
        var attempts = 0
        val flaky =
            bench.query("flaky") {
                attempts += 1
                if (attempts == 1) throw ProbeFailure() else 1
            }
        val graph = TrackedGraph(cells())
        shouldThrow<ProbeFailure> { graph.read(flaky) }
        graph.read(flaky) shouldBe 1
    }

    test("a caller that catches a read's failure reruns once that read succeeds") {
        val bench = QueryBench()
        val failing = bench.query("failing") { if ((read(Cell("a")) ?: 0) == 0) throw ProbeFailure() else 1 }
        val caller = bench.query("caller") { if (readOr(failing, fallback = -1) == -1) "failed" else "ok" }
        val graph = TrackedGraph(cells("a" to 0))
        graph.read(caller) shouldBe "failed"
        graph.change("a" to 1)
        graph.read(caller) shouldBe "ok"
    }

    test("a caller that caught a read's failure reruns when that read returns to its earlier value") {
        val bench = QueryBench()
        val failing = bench.query("failing") { if ((read(Cell("a")) ?: 0) >= 2) throw ProbeFailure() else 1 }
        val caller = bench.query("caller") { readOr(failing, fallback = -1) }
        val graph = TrackedGraph(cells("a" to 0))
        graph.read(caller) shouldBe 1
        graph.change("a" to 2)
        graph.read(caller) shouldBe -1
        graph.change("a" to 0)
        graph.read(caller) shouldBe 1
    }

    test("a caller that catches a read's failure keeps its answer stable while the failure stays") {
        val bench = QueryBench()
        val failing = bench.query("failing") { if ((read(Cell("a")) ?: 0) <= 0) throw ProbeFailure() else 1 }
        val caller = bench.query("caller") { if (readOr(failing, fallback = -1) == -1) "failed" else "ok" }
        val top = bench.query("top") { read(caller).uppercase() }
        val graph = TrackedGraph(cells("a" to 0))
        graph.read(top) shouldBe "FAILED"
        graph.change("a" to -1)
        graph.read(top) shouldBe "FAILED"
        bench.runs(top) shouldBe 1
    }

    test("a cycle gives each member its recovery value and leaves other queries working") {
        val bench = QueryBench()
        lateinit var second: Query<Cells, Int>
        val first = bench.query("first", recovery = { -1 }) { read(second) + 1 }
        second = bench.query("second", recovery = { -2 }) { read(first) + 1 }
        val reader = bench.query("reader") { read(first) * 10 }
        val other = bench.query("other") { read(Cell("a")) }
        val graph = TrackedGraph(cells("a" to 7))
        graph.read(reader) shouldBe -10
        graph.read(first) shouldBe -1
        graph.read(second) shouldBe -2
        graph.read(other) shouldBe 7
    }

    test("every query of a group that reads each other recovers with the whole group, whichever member is read first") {
        listOf(true, false).forEach { firstFirst ->
            val bench = QueryBench()
            lateinit var first: Query<Cells, Int>
            lateinit var second: Query<Cells, Int>
            // first closes a loop on itself before it reads second, which reads first back.
            first = bench.query("first", recovery = { it.size }) { read(first) + read(second) }
            second = bench.query("second", recovery = { 100 + it.size }) { read(first) + 1 }
            val graph = TrackedGraph(cells())
            val order = if (firstFirst) listOf(first, second) else listOf(second, first)

            order.associateWith { graph.read(it) } shouldBe mapOf(first to 2, second to 102)
        }
    }

    test("a member that fails inside a group still lets the member that read it read on, so the group is the same either way") {
        listOf(true, false).forEach { fromZ ->
            val bench = QueryBench()
            lateinit var z: Query<Cells, Int>
            lateinit var x: Query<Cells, Int>
            lateinit var w: Query<Cells, Int>
            z = bench.query("z", recovery = { -3 }) { read(x) + read(w) }
            x =
                bench.query("x", recovery = { -1 }) {
                    read(z)
                    throw ProbeFailure()
                }
            w = bench.query("w", recovery = { -2 }) { read(x) }
            val graph = TrackedGraph(cells())
            val order = if (fromZ) listOf(z, x, w) else listOf(w, x, z)

            order.associateWith { graph.read(it) } shouldBe mapOf(z to -3, x to -1, w to -2)
        }
    }

    test("a fork that reads a group the base checked after the fork was made gives every member the group's value") {
        val bench = QueryBench()
        lateinit var top: Query<Cells, Int>
        val outside =
            bench.query("outside") {
                read(Cell("c"))
                0
            }
        val bottom = bench.query("bottom", recovery = { -30 }) { read(top) }
        val middle = bench.query("middle", recovery = { -20 }) { read(bottom) }
        top = bench.query("top", recovery = { -10 }) { read(middle) + read(outside) }
        val base = TrackedGraph(cells("c" to 0))
        base.read(top)
        base.change("c" to 1)
        val forked = base.forkWith("c" to 2)
        base.read(top)

        listOf(top, middle, bottom).associateWith { forked.read(it) } shouldBe mapOf(top to -10, middle to -20, bottom to -30)
    }

    test("a member of a cycle read after its memo was forgotten takes its own recovery value, not a value of the cycle") {
        val bench = QueryBench()
        lateinit var second: Query<Cells, Int>
        val first = bench.query("first", recovery = { -1 }) { read(second) + 1 }
        second = bench.query("second", recovery = { -2 }) { read(first) + 1 }
        // One memo: reading first keeps first and forgets second, so second enters the cycle through first's memo.
        val graph = TrackedGraph(cells(), GraphLimits(maxMemos = 1))
        graph.read(first) shouldBe -1
        graph.read(second) shouldBe -2
    }

    test("breaking a cycle clears the recovery values of every member") {
        val bench = QueryBench()
        lateinit var second: Query<Cells, Int>
        val first = bench.query("first", recovery = { -1 }) { read(second) + 1 }
        second =
            bench.query("second", recovery = { -2 }) {
                if (read(Cell("loop")) == 1) read(first) + 1 else read(Cell("a")) ?: 0
            }
        val graph = TrackedGraph(cells("loop" to 1, "a" to 5))
        graph.read(first) shouldBe -1
        graph.read(second) shouldBe -2
        graph.change("loop" to 0)
        graph.read(first) shouldBe 6
        graph.read(second) shouldBe 5
    }

    test("a cycle kept across many advances stays stable") {
        val bench = QueryBench()
        lateinit var second: Query<Cells, Int>
        val first = bench.query("first", recovery = { -1 }) { read(second) + (read(Cell("a")) ?: 0) }
        second = bench.query("second", recovery = { -2 }) { read(first) + 1 }
        val graph = TrackedGraph(cells("a" to 0))
        repeat(50) { step ->
            graph.change("a" to step % 3, "unrelated" to step)
            graph.read(second) shouldBe -2
            graph.read(first) shouldBe -1
        }
    }

    test("a dependency that turns into a cycle during verification recovers") {
        val bench = QueryBench()
        lateinit var first: Query<Cells, Int>
        val second =
            bench.query("second", recovery = { -2 }) { if (read(Cell("loop")) == 1) read(first) + 1 else 0 }
        first = bench.query("first", recovery = { -1 }) { read(second) + 1 }
        val graph = TrackedGraph(cells("loop" to 0))
        graph.read(first) shouldBe 1
        graph.change("loop" to 1)
        graph.read(first) shouldBe -1
        graph.read(second) shouldBe -2
    }

    test("a cycle without a recovery value throws a cycle naming its members") {
        val bench = QueryBench()
        lateinit var second: Query<Cells, Int>
        val first = bench.query("first") { read(second) }
        second = bench.query("second") { read(first) }
        val reader = bench.query("reader") { read(first) }
        val cycle = shouldThrow<QueryCycle> { TrackedGraph(cells()).read(reader) }
        cycle.members shouldContainExactlyInAnyOrder listOf(first, second)
    }

    test("readsOf includes reads made through a memo hit") {
        val bench = QueryBench()
        val inner = bench.query("inner") { read(Cell("a")) }
        val outer = bench.query("outer") { (read(inner) ?: 0) + (read(Cell("b")) ?: 0) }
        val graph = TrackedGraph(cells("a" to 1, "b" to 2))
        graph.read(inner)
        graph.pin(GraphWork()).readsOf(outer) shouldBe setOf(inner, Cell("a"), Cell("b"))
    }

    test("readsOf does not enter a key its stop rule names") {
        val bench = QueryBench()
        val inner = bench.query("inner") { read(Cell("a")) }
        val outer = bench.query("outer") { (read(inner) ?: 0) + (read(Cell("b")) ?: 0) }
        val graph = TrackedGraph(cells("a" to 1, "b" to 2))
        graph.pin(GraphWork()).readsOf(outer, stopAt = { it == inner }) shouldBe setOf(inner, Cell("b"))
    }

    test("readsOf reports the current reads of a query below a parent that did not rerun") {
        val bench = QueryBench()
        val child = bench.query("child") { if (read(Cell("useA")) == 1) read(Cell("a")) else read(Cell("b")) }
        val parent = bench.query("parent") { read(child) }
        val graph = TrackedGraph(cells("useA" to 1, "a" to 5, "b" to 5))
        graph.read(parent)
        graph.change("useA" to 0)
        graph.pin(GraphWork()).readsOf(parent) shouldBe setOf(child, Cell("useA"), Cell("b"))
        bench.runs(parent) shouldBe 1
    }

    test("a query that walked another's reads walks again when they change below a result that kept its value") {
        val bench = QueryBench()
        val child = bench.query("child") { if (read(Cell("useA")) == 1) read(Cell("a")) else read(Cell("b")) }
        val parent = bench.query("parent") { read(child) }
        val found = bench.query("found") { readsOf(parent) }
        val graph = TrackedGraph(cells("useA" to 1, "a" to 5, "b" to 5))
        graph.read(found) shouldBe setOf(child, Cell("useA"), Cell("a"))
        graph.change("useA" to 0)
        graph.read(found) shouldBe setOf(child, Cell("useA"), Cell("b"))
        graph.change("a" to 6)
        graph.read(found)
        bench.runs(found) shouldBe 2
    }

    test("work asked for its keys lists each result the graph gained, also an equal rerun and what a merged fork computed") {
        val bench = QueryBench()
        val parity = bench.query("parity") { (read(Cell("a")) ?: 0) % 2 }
        val onB = bench.query("onB") { read(Cell("b")) ?: 0 }
        val graph = TrackedGraph(cells("a" to 2))
        val listed = mutableListOf<GraphKey<*>>()

        fun <T> listing(block: (GraphWork) -> T): T = GraphWork.counted({ listed += it.recomputed() }, listKeys = true, block)

        listing { graph.pin(it).read(parity) }
        graph.change("a" to 4)
        listing { graph.pin(it).read(parity) } shouldBe 0
        listed shouldBe listOf(parity, parity)
        val forked = graph.forkWith("b" to 1)
        // A fork is scratch until merged: what it computes is listed by the merge that keeps it.
        listing { forked.pin(it).read(onB) } shouldBe 1
        listed shouldBe listOf(parity, parity)
        listing { graph.merge(forked, it) } shouldBe true
        listed shouldBe listOf(parity, parity, onB)
    }

    test("work not asked for its keys refuses to list them") {
        shouldThrow<IllegalStateException> { GraphWork.counted({ it.recomputed() }) {} }
    }

    test("a run overtaken by a new revision and then an undo leaves no wrong answer") {
        val bench = QueryBench()
        val gate = Gate()
        lateinit var child: Query<Cells, Int>
        child =
            bench.query("child") {
                val value = (read(Cell("a")) ?: 0) % 2
                if (bench.runs(child) == 1) gate.hold()
                value
            }
        val parent = bench.query("parent") { read(child) * 100 }
        val graph = TrackedGraph(cells("a" to 1))
        var overtaken: Result<Int>? = null
        val reader = Thread { overtaken = runCatching { graph.read(parent) } }
        reader.start()
        gate.awaitHeld()
        graph.change("a" to 2)
        graph.read(parent) shouldBe 0
        graph.change("a" to 1)
        gate.open()
        reader.join()
        checkNotNull(overtaken).exceptionOrNull().shouldBeInstanceOf<StaleRevision>()
        graph.read(parent) shouldBe freshComputation(cells("a" to 1), parent)
    }

    test("a chain of 10,000 queries computes, and gives the same answer from a cold and a warm graph") {
        val chain = QueryBench().chain(10_000, Cell("a"))
        TrackedGraph(cells("a" to 1)).read(chain.last()) shouldBe 10_000

        val warm = TrackedGraph(cells("a" to 1))
        warm.read(chain[5_000]) shouldBe 5_001
        warm.read(chain.last()) shouldBe 10_000
        warm.change("a" to 2)
        warm.read(chain.last()) shouldBe 10_001
        warm.change("unrelated" to 1)
        warm.read(chain.last()) shouldBe 10_001
    }

    test("a query's own failure crosses a fresh stack unchanged, and so does a stale revision") {
        val bench = QueryBench()
        val failure = ProbeFailure("deep failure")
        val failing = bench.chain(1_000, Cell("a")) { level -> if (level == 0) throw failure }
        val thrown = shouldThrow<ProbeFailure> { TrackedGraph(cells()).read(failing.last()) }
        thrown shouldBeSameInstanceAs failure

        lateinit var graph: TrackedGraph<Cells>
        val overtaking = QueryBench().chain(1_000, Cell("a")) { level -> if (level == 0) graph.change("a" to 9) }
        graph = TrackedGraph(cells())
        shouldThrow<StaleRevision> { graph.read(overtaking.last()) }
    }

    test("a read started on a thread outside the pool still has the full depth") {
        // Each level spends a large share of the caller's small stack, so the chain only completes when no level
        // runs on the caller's thread.
        fun spend(frames: Int): Int = if (frames == 0) 0 else 1 + spend(frames - 1)
        val chain = QueryBench().chain(200, Cell("a")) { spend(4_000) }
        val outcome = onThread(stackBytes = 256L * 1024) { TrackedGraph(cells("a" to 1)).read(chain.last()) }
        outcome.getOrThrow() shouldBe 200
    }

    test("a fork sees its overlay, and the base does not") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val base = TrackedGraph(cells("a" to 1))
        val forked = base.forkWith("a" to 2)
        forked.read(onA) shouldBe 2
        base.read(onA) shouldBe 1
    }

    test("a fork reuses results that exclude the overlay") {
        val bench = QueryBench()
        val onB = bench.query("onB") { read(Cell("b")) }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        base.read(onB)
        base.forkWith("a" to 2).read(onB) shouldBe 1
        bench.runs(onB) shouldBe 1
    }

    test("a fork recomputes results that read the overlay") {
        val bench = QueryBench()
        val onA = bench.query("onA") { (read(Cell("a")) ?: 0) * 10 }
        val base = TrackedGraph(cells("a" to 1))
        base.read(onA)
        base.forkWith("a" to 2).read(onA) shouldBe 20
        bench.runs(onA) shouldBe 2
    }

    test("a fork stops propagation at a rerun with an equal result") {
        val bench = QueryBench()
        val parity = bench.query("parity") { (read(Cell("a")) ?: 0) % 2 }
        val topParity = bench.query("topParity") { if (read(parity) == 0) "even" else "odd" }
        val base = TrackedGraph(cells("a" to 2))
        base.read(topParity)
        base.forkWith("a" to 4).read(topParity) shouldBe "even"
        bench.runs(parity) shouldBe 2
        bench.runs(topParity) shouldBe 1
    }

    test("a fork's reads throw a stale revision once the base moves on, and a new fork answers") {
        val bench = QueryBench()
        val shared = bench.query("shared") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(shared) + 1 }
        val base = TrackedGraph(cells("a" to 1))
        base.read(top)
        val forked = base.forkWith("b" to 2)
        forked.read(top) shouldBe 2
        base.change("a" to 3)
        shouldThrow<StaleRevision> { forked.read(top) }
        shouldThrow<StaleRevision> { forked.read(Cell("a")) }
        base.forkWith("b" to 2).read(top) shouldBe 4
    }

    test("a fork's reads throw a stale revision once the base is reset") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val base = TrackedGraph(cells("a" to 1))
        val forked = base.forkWith("b" to 5)
        base.reset(cells("a" to 3))
        shouldThrow<StaleRevision> { forked.read(onA) }
    }

    test("a fork of one changed input reuses every unrelated result of the base without checking it") {
        val bench = QueryBench()
        val readers = List(100) { index -> bench.query("reader$index") { read(Cell("c$index")) ?: 0 } }
        val base = TrackedGraph(cells())
        readers.forEach { base.read(it) }
        val forked = base.forkWith("c0" to 7)
        val work = GraphWork()
        val pinned = forked.pin(work)
        readers.map { pinned.read(it) } shouldBe listOf(7) + List(99) { 0 }
        work.counts() shouldBe GraphWork.Counts(computed = 1, read = 101)
    }

    test("a fork made while the base still has unchecked changes answers right after the base checks them") {
        val bench = QueryBench()
        // The base checks gate only after the fork was made, and only then does gate read x, the fork's overlay.
        val gate = bench.query("gate") { if (read(Cell("switch")) == 1) (read(Cell("x")) ?: 0) - 1 else 0 }
        val top = bench.query("top") { read(gate) + 1 }
        val base = TrackedGraph(cells("switch" to 0, "x" to 1))
        base.read(top) shouldBe 1
        base.change("switch" to 1)
        val forked = base.forkWith("x" to 5)
        base.read(top) shouldBe 1
        // In the fork switch is 1 and x is 5, so gate is 4.
        forked.read(top) shouldBe 5
        bench.runs(top) shouldBe 2
    }

    test("a fork's results never reach the base") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val fresh = bench.query("fresh") { read(Cell("a")) }
        val base = TrackedGraph(cells("a" to 1))
        base.read(onA)
        val forked = base.forkWith("a" to 2)
        forked.read(onA) shouldBe 2
        forked.read(fresh) shouldBe 2
        base.read(onA) shouldBe 1
        base.read(fresh) shouldBe 1
        base.change("b" to 1)
        base.read(onA) shouldBe 1
        base.read(fresh) shouldBe 1
    }

    test("evicting a memo costs a rerun and never a wrong value") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + 1 }
        val others = List(3) { index -> bench.query("other$index") { read(Cell("b")) ?: index } }
        val graph = TrackedGraph(cells("a" to 1), GraphLimits(maxMemos = 2))
        graph.read(top) shouldBe 2
        val evicting = GraphWork()
        others.forEach { graph.pin(evicting).read(it) }
        graph.change("a" to 5)
        graph.read(top) shouldBe 6
        graph.read(onA) shouldBe 5
        bench.runs(onA) shouldBe 2
        // The reads that stored past the limit evicted, so their work carries the evictions.
        evicting.counts().evicted shouldBeGreaterThan 0
    }

    test("reset forgets every memo") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val graph = TrackedGraph(cells("a" to 1))
        graph.read(onA)
        graph.reset(cells("a" to 1))
        graph.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 2
    }

    test("a pin counts the queries it computed, and a change nothing read costs a later read nothing") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + 1 }
        val graph = TrackedGraph(cells("a" to 1, "b" to 1))
        val first = GraphWork()
        graph.pin(first).read(top)
        graph.change("b" to 2)
        val second = GraphWork()
        graph.pin(second).read(top)
        first.counts() shouldBe GraphWork.Counts(computed = 2, read = 3)
        // Nothing read b, so nothing is checked again.
        second.counts() shouldBe GraphWork.Counts(read = 1)
    }

    test("a pin counts every read, also of a memo already current at its revision") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + read(onA) }
        val graph = TrackedGraph(cells("a" to 1))
        graph.read(top)
        val work = GraphWork()
        val pinned = graph.pin(work)
        pinned.read(top)
        pinned.read(onA)
        work.counts() shouldBe GraphWork.Counts(read = 2)
    }

    test("an advance marks the readers of what changed and no one else, at any number of other queries") {
        listOf(10, 10_000).forEach { size ->
            val bench = QueryBench()
            val readers = List(size) { index -> bench.query("reader$index") { read(Cell("c$index")) ?: 0 } }
            val sum = bench.query("sum") { read(readers[0]) + read(readers[1]) }
            val graph = TrackedGraph(cells())
            readers.forEach { graph.read(it) }
            graph.read(sum)
            val advance = GraphWork()
            graph.change("c0" to 3, work = advance)
            val reads = GraphWork()
            val pinned = graph.pin(reads)
            readers.forEach { pinned.read(it) }
            pinned.read(sum) shouldBe 3
            advance.counts() shouldBe GraphWork.Counts(dirtied = 2)
            // The pinned reads, and reader0 and sum reading again.
            reads.counts() shouldBe GraphWork.Counts(computed = 2, read = size + 4L)
        }
    }

    test("a reader of a query that reran to an equal value is cleaned, not rerun") {
        val bench = QueryBench()
        val parity = bench.query("parity") { (read(Cell("a")) ?: 0) % 2 }
        val top = bench.query("top") { if (read(parity) == 0) "even" else "odd" }
        val graph = TrackedGraph(cells("a" to 2))
        graph.read(top)
        graph.change("a" to 4)
        val work = GraphWork()
        graph.pin(work).read(top) shouldBe "even"
        work.counts() shouldBe GraphWork.Counts(computed = 1, cleaned = 1, read = 2)
    }

    test("a forgotten result keeps what read it, so its readers do not rerun after an unrelated change") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + 1 }
        // One memo: storing top forgets onA.
        val graph = TrackedGraph(cells("a" to 1), GraphLimits(maxMemos = 1))
        val first = GraphWork()
        graph.pin(first).read(top) shouldBe 2
        first.countsByKind().getValue("Probe").evicted shouldBe 1
        graph.change("b" to 1)
        graph.read(top) shouldBe 2
        bench.runs(top) shouldBe 1
        bench.runs(onA) shouldBe 1
        graph.change("a" to 5)
        graph.read(top) shouldBe 6
    }

    test("counted work reaches its recorder with what the reads did, also when they fail") {
        val graph = TrackedGraph(cells("a" to 1))
        val failing = QueryBench().query("failing") { read(Cell("a")) ?: error("no a") }
        val recorded = mutableListOf<GraphWork.Counts>()
        GraphWork.counted({ recorded += it.counts() }) { work -> graph.pin(work).read(failing) } shouldBe 1
        graph.change("a" to null)
        shouldThrow<IllegalStateException> { GraphWork.counted({ recorded += it.counts() }) { work -> graph.pin(work).read(failing) } }
        recorded shouldBe
            listOf(GraphWork.Counts(computed = 1, read = 2), GraphWork.Counts(computed = 1, read = 2))
    }

    test("a key's kind is the simple name of its class, and anonymous for a key whose class has none") {
        Cell("a").kind shouldBe "Cell"
        object : InputKey<Cells, Int?> {
            override fun read(environment: Cells): Int? = null
        }.kind shouldBe "anonymous"
    }

    test("a part of a table names its table in its kind, so work on one table counts apart from another's") {
        Row(CellTable, "a").kind shouldBe "Row(CellTable)"
        Rows(CellTable).kind shouldBe "Rows(CellTable)"
        RowOf(Doubled, "a").kind shouldBe "RowOf(Doubled)"
        DerivedRows(Doubled).kind shouldBe "DerivedRows(Doubled)"
    }

    test("a pin counts its work by the kind of key it computed, read or walked") {
        val onA = QueryBench().query("onA") { read(Cell("a")) ?: 0 }
        val graph = TrackedGraph(cells("a" to 1))
        val work = GraphWork()
        graph.pin(work).read(onA)
        graph.pin(work).readsOf(onA)
        work.countsByKind() shouldBe
            mapOf(
                "Probe" to GraphWork.Counts(computed = 1, read = 1),
                "Cell" to GraphWork.Counts(walked = 1, read = 1),
            )
    }

    test("work that escapes counted cannot count any more, since its recorder already has it") {
        val onA = QueryBench().query("onA") { read(Cell("a")) }
        val escaped = GraphWork.counted({}) { it }
        shouldThrow<IllegalStateException> { TrackedGraph(cells("a" to 1)).pin(escaped).read(onA) }
    }

    test("a pin counts every key a walk of reads visits") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + (read(Cell("b")) ?: 0) }
        val graph = TrackedGraph(cells("a" to 1, "b" to 1))
        graph.read(top)
        val work = GraphWork()
        graph.pin(work).readsOf(top)
        work.counts().walked shouldBe 3
    }

    test("a fork reuses a result the base computes at the fork's revision after the fork was made") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        val forked = base.forkWith("b" to 2)
        base.read(onA)
        forked.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 1
    }

    test("a fork recomputes, and answers right, when the base evicts what it trusted") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + (read(Cell("b")) ?: 0) }
        val others = List(3) { index -> bench.query("other$index") { read(Cell("c")) ?: index } }
        val base = TrackedGraph(cells("a" to 1, "b" to 1), GraphLimits(maxMemos = 2))
        base.read(top)
        val forked = base.forkWith("b" to 5)
        others.forEach { base.read(it) }
        forked.read(top) shouldBe 6
        forked.read(onA) shouldBe 1
    }

    test("a fork merged into a base still at its revision gives the base its results without a rerun") {
        val bench = QueryBench()
        val onA = bench.query("onA") { (read(Cell("a")) ?: 0) * 10 }
        val onB = bench.query("onB") { read(Cell("b")) }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        base.read(onA)
        base.read(onB)
        val forked = base.forkWith("a" to 2)
        forked.read(onA) shouldBe 20
        base.merge(forked) shouldBe true
        base.revision shouldBe forked.revision
        base.read(onA) shouldBe 20
        base.read(onB) shouldBe 1
        bench.runs(onA) shouldBe 2
        bench.runs(onB) shouldBe 1
    }

    test("a fork is not merged once the base moved on, and the base keeps its own state") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val base = TrackedGraph(cells("a" to 1))
        base.read(onA)
        val forked = base.forkWith("a" to 2)
        forked.read(onA)
        base.change("b" to 1)
        base.merge(forked) shouldBe false
        base.read(onA) shouldBe 1
    }

    test("a fork is not merged into a base that was reset since") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val base = TrackedGraph(cells("a" to 1))
        val forked = base.forkWith("a" to 2)
        forked.read(onA)
        base.reset(cells("a" to 1))
        base.merge(forked) shouldBe false
        base.read(onA) shouldBe 1
    }

    test("a fork is current only while its base stays at the revision it started from and is not reset") {
        val base = TrackedGraph(cells("a" to 1))
        val moved = base.forkWith("a" to 2)
        base.isCurrentFork(moved) shouldBe true
        base.change("b" to 1)
        base.isCurrentFork(moved) shouldBe false
        val reset = base.forkWith("a" to 2)
        base.reset(cells("a" to 1))
        base.isCurrentFork(reset) shouldBe false
        TrackedGraph(cells("a" to 1)).isCurrentFork(base.forkWith("a" to 2)) shouldBe false
    }
}
