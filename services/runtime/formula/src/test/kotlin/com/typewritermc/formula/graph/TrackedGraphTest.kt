package com.typewritermc.formula.graph

import com.typewritermc.formula.testing.Cell
import com.typewritermc.formula.testing.CellTable
import com.typewritermc.formula.testing.Cells
import com.typewritermc.formula.testing.Doubled
import com.typewritermc.formula.testing.Gate
import com.typewritermc.formula.testing.ProbeFailure
import com.typewritermc.formula.testing.QueryBench
import com.typewritermc.formula.testing.TableBench
import com.typewritermc.formula.testing.cells
import com.typewritermc.formula.testing.change
import com.typewritermc.formula.testing.changeRows
import com.typewritermc.formula.testing.forkRows
import com.typewritermc.formula.testing.forkWith
import com.typewritermc.formula.testing.freshComputation
import com.typewritermc.formula.testing.heldOnFirstRun
import com.typewritermc.formula.testing.onThread
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.readOr
import com.typewritermc.formula.testing.row
import com.typewritermc.testkit.cases
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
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

    test("a read that another one overtook between finding an outdated result and rerunning it gives the new one") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val top = bench.query("top") { read(onA) }
        val graph = TrackedGraph(cells("a" to 1))
        graph.read(top)
        graph.change("a" to 2)

        // Asked after the read found the outdated result and before it claims the query.
        var overtaken = false
        val slower =
            graph.pin(GraphWork()) {
                if (!overtaken) {
                    overtaken = true
                    graph.read(top) shouldBe 2
                }
                true
            }

        slower.read(top) shouldBe 2
        overtaken shouldBe true
        bench.runs(top) shouldBe 2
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

    test("a read that may not run a query is refused instead of running it or waiting, and stores nothing of it") {
        val bench = QueryBench()
        val gate = Gate()
        val held = bench.heldOnFirstRun("held", gate)
        val cheap = bench.query("cheap") { read(Cell("b")) ?: 0 }
        val reader = bench.query("reader") { read(cheap) + read(held) }
        val graph = TrackedGraph(cells("a" to 1, "b" to 2))

        fun asked(runs: (Query<*, *>) -> Boolean) = runCatching { graph.pin(GraphWork(), runs).read(reader) }

        asked { it != held }.exceptionOrNull().shouldBeInstanceOf<RunRefused>()
        bench.runs(held) shouldBe 0
        bench.runs(cheap) shouldBe 1

        val computing = Thread { graph.read(held) }
        computing.start()
        gate.awaitHeld()
        asked { true }.exceptionOrNull().shouldBeInstanceOf<RunRefused>()
        gate.open()
        computing.join()

        asked { it != held }.getOrThrow() shouldBe 3
        bench.runs(held) shouldBe 1

        graph.change("a" to 5)
        asked { it != held }.exceptionOrNull().shouldBeInstanceOf<RunRefused>()
        graph.read(held)
        asked { it != held }.getOrThrow() shouldBe 7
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

    test("a chain closed into a cycle and read from its middle runs each member a bounded number of times, however long") {
        val runs =
            listOf(100, 400).map { length ->
                val bench = QueryBench()
                val chain = bench.closableChain(length, Cell("closed"))
                val graph = TrackedGraph(cells("closed" to 0))
                graph.read(chain.last()) shouldBe length - 1
                // Closing marks every link, so a read from the middle cleans down to the first link before it meets the cycle.
                graph.change("closed" to 1)
                graph.read(chain[length / 2]) shouldBe -1
                chain.forEach { link -> graph.read(link) shouldBe -1 }
                chain.sumOf { link -> bench.runs(link) }
            }
        runs[1] shouldBeLessThanOrEqual runs[0] * 4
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

    test("a fork answers for its own environment after its base moves on, and reuses what the base's change does not reach") {
        val bench = QueryBench()
        val shared = bench.query("shared") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(shared) + 1 }
        val onB = bench.query("onB") { read(Cell("b")) ?: 0 }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        base.read(top)
        base.read(onB)
        val forked = base.forkWith("c" to 2)
        forked.read(top) shouldBe 2
        base.change("a" to 3)
        base.read(top) shouldBe 4
        forked.read(top) shouldBe 2
        forked.read(Cell("a")) shouldBe 1
        forked.read(onB) shouldBe 1
        bench.runs(top) shouldBe 2
        bench.runs(onB) shouldBe 1
    }

    test("a fork does not take a result its base computed from a change the base made after the fork was made") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val base = TrackedGraph(cells("a" to 1))
        val forked = base.forkWith("b" to 1)
        base.change("a" to 2)
        base.read(onA) shouldBe 2
        forked.read(onA) shouldBe 1
    }

    test("a fork that advances to a revision its base already numbered a result it holds still sees that result change") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) ?: 0 }
        val top = bench.query("top") { read(onA) + 100 }
        val base = TrackedGraph(cells("a" to 0))
        base.read(onA)
        // The base has a change of a unchecked when the fork is made, then moves on and checks it four revisions later.
        base.change("a" to 1)
        val forked = base.forkWith("c" to 0)
        repeat(4) { base.change("x" to it) }
        base.read(onA) shouldBe 1
        // The fork holds the base's result, which the base numbered at a revision the fork has not reached yet.
        forked.read(top) shouldBe 101
        forked.change("d" to 1)
        forked.change("d" to 2)
        // Now the fork changes a at the revision the base numbered the result it holds at.
        forked.change("a" to 5)
        forked.read(top) shouldBe 105
    }

    test("a result a fork copied from its base and found unchanged reaches the fork's readers when the fork advances") {
        val bench = QueryBench()
        val tens = bench.query("tens") { (read(Cell("b")) ?: 0) / 10 }
        val sum = bench.query("sum") { read(tens) + (read(Cell("a")) ?: 0) }
        val top = bench.query("top") { read(sum) + 1 }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        base.read(sum)
        // The fork copies sum, whose read of tens changed, and finds tens the same; top is the fork's own.
        val forked = base.forkWith("b" to 2)
        forked.read(top) shouldBe 2
        forked.change("a" to 5)
        forked.read(top) shouldBe 6
    }

    test(
        "a result the fork reads from its base no longer holds once the fork changes what it reads, though an older memo of it read the fork's first change",
    ) {
        val bench = QueryBench()
        val gate = bench.query("gate") { if (read(Cell("switch")) == 1) read(Cell("x")) ?: 0 else read(Cell("switch")) ?: 0 }
        val base = TrackedGraph(cells("switch" to 1, "x" to 0))
        base.read(gate)
        base.change("switch" to 2)
        // The fork's change of x reaches the base's memo of gate as it stood, which read x.
        val forked = base.forkWith("x" to 5)
        // The base checks gate after the fork was made; it reads switch alone now, which the fork reads the same.
        base.read(gate) shouldBe 2
        forked.read(gate) shouldBe 2
        forked.change("switch" to 7)
        forked.read(gate) shouldBe 7
    }

    test("a fork lists what changed in its base only up to the fork's making") {
        val base = TrackedGraph(cells("el/1" to 1, "el/2" to 1))
        base.read(Cell("el/1"))
        val since = base.revision
        val forked = base.forkRows("el/2" to 2)
        base.changeRows("el/1" to 9)
        forked.pin(GraphWork()).changes(CellTable, emptyList(), since = since)?.keys shouldBe setOf("el/2")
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

    test("a graph keeps every result it computed, however many, so reading them again computes none") {
        val bench = QueryBench()
        val results = List(cases(20_000, 250_000)) { index -> bench.query("result-$index") { (read(Cell("a")) ?: 0) + index } }
        val graph = TrackedGraph(cells("a" to 1))
        results.forEach { graph.read(it) }
        val again = GraphWork()
        results.forEachIndexed { index, result -> graph.pin(again).read(result) shouldBe 1 + index }
        again.counts().computed shouldBe 0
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

    test("a fork computes for itself a result its base computes only after the fork was made") {
        val bench = QueryBench()
        val onA = bench.query("onA") { read(Cell("a")) }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        val forked = base.forkWith("b" to 2)
        base.read(onA)
        forked.read(onA) shouldBe 1
        bench.runs(onA) shouldBe 2
    }

    test("a fork of a fork answers for its own environment, and the fork it was made from still answers for its own") {
        val bench = QueryBench()
        val sum = bench.query("sum") { (read(Cell("a")) ?: 0) + (read(Cell("b")) ?: 0) }
        val onC = bench.query("onC") { read(Cell("c")) ?: 0 }
        val base = TrackedGraph(cells("a" to 1, "b" to 1, "c" to 1))
        base.read(sum)
        base.read(onC)
        val first = base.forkWith("a" to 10)
        first.read(sum) shouldBe 11
        val second = first.forkWith("b" to 20)
        second.read(sum) shouldBe 30
        first.read(sum) shouldBe 11
        second.read(onC) shouldBe 1
        first.change("a" to 100)
        first.read(sum) shouldBe 101
        second.read(sum) shouldBe 30
        bench.runs(onC) shouldBe 1
    }

    test("a fork that advanced several times merges into a base still at its revision, keeping its results") {
        val bench = QueryBench()
        val onA = bench.query("onA") { (read(Cell("a")) ?: 0) * 10 }
        val onB = bench.query("onB") { read(Cell("b")) ?: 0 }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        base.read(onA)
        base.read(onB)
        val forked = base.forkWith("a" to 2)
        forked.change("a" to 3)
        forked.change("b" to 4)
        forked.read(onA) shouldBe 30
        forked.read(onB) shouldBe 4
        base.merge(forked) shouldBe true
        base.revision shouldBe forked.revision
        base.read(onA) shouldBe 30
        base.read(onB) shouldBe 4
        bench.runs(onA) shouldBe 2
        bench.runs(onB) shouldBe 2
        base.change("a" to 5)
        base.read(onA) shouldBe 50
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

    test("a merge keeps what the base computed after the fork was made, and what the fork computed") {
        val bench = QueryBench()
        val onA = bench.query("onA") { (read(Cell("a")) ?: 0) * 10 }
        val onB = bench.query("onB") { read(Cell("b")) ?: 0 }
        val both = bench.query("both") { read(onA) + read(onB) }
        val base = TrackedGraph(cells("a" to 1, "b" to 1))
        val forked = base.forkWith("a" to 2)
        forked.read(onA) shouldBe 20
        // The base reads after the fork was made: a result the fork never had, and one over what the fork changed.
        base.read(onB) shouldBe 1
        base.read(both) shouldBe 11
        base.merge(forked) shouldBe true
        base.read(onB) shouldBe 1
        base.read(onA) shouldBe 20
        base.read(both) shouldBe 21
        bench.runs(onB) shouldBe 1
        bench.runs(onA) shouldBe 2
        bench.runs(both) shouldBe 2
    }

    test("a merge into a base that wrote nothing since the fork was made marks nothing, since the fork already marked what it changed") {
        val bench = QueryBench()
        val chain = bench.chain(50, Cell("a"))
        val base = TrackedGraph(cells("a" to 1))
        base.read(chain.last())
        val forked = base.forkWith("a" to 2)
        // The fork reads only the bottom, so the rest of the chain stays marked in it.
        forked.read(chain.first()) shouldBe 2
        val work = GraphWork()
        base.merge(forked, work) shouldBe true
        work.counts().dirtied shouldBe 0
        base.read(chain.last()) shouldBe 51
        bench.runs(chain.last()) shouldBe 2
    }

    test(
        "a merge keeps what the base stored, cleaned, settled and resolved after the fork was made, and marks each of " +
            "those that read what the fork changed",
    ) {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val queries = QueryBench()
        val onB = queries.query("onB") { read(row("b")) ?: 0 }
        val parity = queries.query("parity") { (read(row("c")) ?: 0) % 2 }
        val odd = queries.query("odd") { read(parity) == 1 }
        val both = queries.query("both") { (read(row("a")) ?: 0) + read(onB) }
        val doubledA = queries.query("doubledA") { read(doubled.row("a")) }
        val doubledB = queries.query("doubledB") { read(doubled.row("b")) }
        val threes = queries.query("threes") { read(byValue.row("n3"))?.keys.orEmpty() }
        val graph = TrackedGraph(cells("a" to 1, "b" to 3, "c" to 1))
        graph.read(odd)
        // Unchecked when the fork is made: the base reruns parity to an equal value and finds odd unchanged.
        graph.changeRows("c" to 3)
        val forked = graph.forkRows("a" to 3)
        forked.read(row("a")) shouldBe 3
        graph.read(onB) shouldBe 3
        graph.read(odd) shouldBe true
        graph.read(both) shouldBe 4
        graph.read(doubledA) shouldBe 2
        graph.read(doubledB) shouldBe 6
        graph.read(threes) shouldBe setOf("b", "c")
        val derived = tables.derived(doubled).size
        val filed = tables.filed(byValue).size
        graph.merge(forked) shouldBe true
        graph.read(onB) shouldBe 3
        graph.read(odd) shouldBe true
        graph.read(both) shouldBe 6
        graph.read(doubledA) shouldBe 6
        graph.read(doubledB) shouldBe 6
        graph.read(threes) shouldBe setOf("a", "b", "c")
        queries.runs(onB) shouldBe 1
        queries.runs(parity) shouldBe 2
        queries.runs(odd) shouldBe 1
        queries.runs(both) shouldBe 2
        queries.runs(doubledB) shouldBe 1
        tables.derived(doubled).drop(derived) shouldBe listOf("a")
        tables.filed(byValue).drop(filed) shouldBe listOf("a")
    }

    test(
        "a merge keeps the rows of a table and an index the fork settled in full, without a row the base derived of a source row the fork removed",
    ) {
        val tables = TableBench()
        val doubled = tables.each("doubled", CellTable) { _, row -> row * 2 }
        val byValue = tables.index("byValue", CellTable) { _, row -> mapOf("n$row" to row) }
        val graph = TrackedGraph(cells("a" to 1, "b" to 2))
        val forked = graph.forkRows("b" to null)
        // Neither graph read the table or the index before, so each settles them in full on its own.
        forked.read(doubled.rows()) shouldBe mapOf("a" to 2)
        forked.read(byValue.keys()) shouldBe setOf("n1")
        graph.read(doubled.rows()) shouldBe mapOf("a" to 2, "b" to 4)
        graph.read(byValue.keys()) shouldBe setOf("n1", "n2")
        graph.merge(forked) shouldBe true
        graph.read(doubled.rows()) shouldBe mapOf("a" to 2)
        graph.read(byValue.keys()) shouldBe setOf("n1")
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

    test("a fork is stale only once its base, or a graph its base was forked from, is reset") {
        val base = TrackedGraph(cells("a" to 1))
        val forked = base.forkWith("a" to 2)
        val again = forked.forkWith("a" to 3)
        base.change("b" to 1)
        forked.stale shouldBe false
        base.reset(cells("a" to 1))
        forked.stale shouldBe true
        again.stale shouldBe true
    }
}
