package com.typewritermc.formula.testing

import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.Fold
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.InputTable
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.Row
import com.typewritermc.formula.graph.Table
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.graph.UntrackedEnvironment
import io.kotest.matchers.shouldBe
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.random.Random

/** The environment of graph tests: named integer cells. A name that is absent reads as null. */
typealias Cells = Map<String, Int>

/** An input of the graph: one named cell. */
data class Cell(
    val name: String,
) : InputKey<Cells, Int?> {
    override fun read(environment: Cells): Int? = environment[name]
}

/** The cells as a table: a cell's name split at "/" is its path, so "quest/a" sits under the prefix ["quest"]. */
object CellTable : InputTable<Cells, String, Int> {
    override fun read(
        environment: Cells,
        key: String,
    ): Int? = environment[key]

    override fun readUnder(
        environment: Cells,
        prefix: List<Any>,
    ): Map<String, Int> = environment.filterKeys { path(it).take(prefix.size) == prefix }

    override fun path(key: String): List<Any> = key.split("/")
}

/** The row of [CellTable] named [name]. */
fun row(name: String): Row<Cells, String, Int> = Row(CellTable, name)

/**
 * Builds derived tables and sums over tables that count their own work, so a test observes from outside the graph which
 * rows were derived and which rows a sum applied. Two tables or sums of one bench with the same name are the same key.
 */
class TableBench {
    private val derived = ConcurrentHashMap<String, CopyOnWriteArrayList<String>>()
    private val applied = ConcurrentHashMap<String, AtomicInteger>()
    private val filed = ConcurrentHashMap<String, CopyOnWriteArrayList<String>>()
    private val paths = ConcurrentHashMap<String, AtomicInteger>()

    /**
     * A table whose row under a key is [derive] of [source]'s row under it, absent where [derive] gives null or [covers]
     * leaves the source row out.
     */
    fun <S : Any> each(
        name: String,
        source: Table<Cells, String, S>,
        covers: (key: String, row: S) -> Boolean = { _, _ -> true },
        derive: QueryReads<Cells>.(key: String, row: S) -> Int?,
    ): EachTable<Cells, String, S, Int> = Derived(name, this, source, covers, derive)

    /** An index of [source]: the source row under a key files under each key of [entries], with its value there. */
    fun <S : Any> index(
        name: String,
        source: Table<Cells, String, S>,
        entries: QueryReads<Cells>.(key: String, row: S) -> Map<String, Int>,
    ): IndexTable<Cells, String, S, String, Int> = Indexed(name, this, source, entries)

    /** The sum of the rows of [table] under [prefix]. */
    fun sum(
        name: String,
        table: Table<Cells, String, Int>,
        prefix: List<Any> = emptyList(),
    ): Fold<Cells, String, Int, Int> = Sum(name, this, table, prefix)

    /** The keys of every row [table] derived, in every graph and fork, one entry per derivation. */
    fun derived(table: EachTable<Cells, String, *, Int>): List<String> = derived[(table as Derived<*>).name].orEmpty()

    /** The source keys of every row [index] filed, in every graph and fork, one entry per filing. */
    fun filed(index: IndexTable<Cells, String, *, String, Int>): List<String> = filed[(index as Indexed<*>).name].orEmpty()

    /** How many rows [sum] added or removed, in every graph and fork. */
    fun applied(sum: Fold<Cells, String, Int, Int>): Int = applied[(sum as Sum).name]?.get() ?: 0

    /** How often the graph asked [table] where one of its rows sits, in every graph and fork. */
    fun pathsAsked(table: EachTable<Cells, String, *, Int>): Int = paths[(table as Derived<*>).name]?.get() ?: 0

    private class Derived<S : Any>(
        val name: String,
        private val bench: TableBench,
        override val source: Table<Cells, String, S>,
        private val covering: (String, S) -> Boolean,
        private val body: QueryReads<Cells>.(String, S) -> Int?,
    ) : EachTable<Cells, String, S, Int> {
        override fun covers(
            key: String,
            row: S,
        ): Boolean = covering(key, row)

        override fun path(key: String): List<Any> =
            source.path(key).also { bench.paths.computeIfAbsent(name) { AtomicInteger() }.incrementAndGet() }

        context(reads: QueryReads<Cells>)
        override fun derive(
            key: String,
            row: S,
        ): Int? {
            bench.derived.computeIfAbsent(name) { CopyOnWriteArrayList() } += key
            return reads.body(key, row)
        }

        override fun equals(other: Any?): Boolean = other is Derived<*> && other.name == name && other.bench === bench

        override fun hashCode(): Int = name.hashCode()

        override fun toString(): String = name
    }

    private class Indexed<S : Any>(
        val name: String,
        private val bench: TableBench,
        override val source: Table<Cells, String, S>,
        private val body: QueryReads<Cells>.(String, S) -> Map<String, Int>,
    ) : IndexTable<Cells, String, S, String, Int> {
        context(reads: QueryReads<Cells>)
        override fun entries(
            key: String,
            row: S,
        ): Map<String, Int> {
            bench.filed.computeIfAbsent(name) { CopyOnWriteArrayList() } += key
            return reads.body(key, row)
        }

        override fun equals(other: Any?): Boolean = other is Indexed<*> && other.name == name && other.bench === bench

        override fun hashCode(): Int = name.hashCode()

        override fun toString(): String = name
    }

    private class Sum(
        val name: String,
        private val bench: TableBench,
        override val table: Table<Cells, String, Int>,
        override val prefix: List<Any>,
    ) : Fold<Cells, String, Int, Int> {
        override val empty: Int = 0

        override fun add(
            total: Int,
            key: String,
            row: Int,
        ): Int = total + row.also { count() }

        override fun remove(
            total: Int,
            key: String,
            row: Int,
        ): Int = total - row.also { count() }

        private fun count() = bench.applied.computeIfAbsent(name) { AtomicInteger() }.incrementAndGet()

        override fun equals(other: Any?): Boolean = other is Sum && other.name == name && other.bench === bench

        override fun hashCode(): Int = name.hashCode()

        override fun toString(): String = name
    }
}

/** A query's own failure, as a provider would throw it. */
class ProbeFailure(
    message: String = "probe failed",
) : RuntimeException(message)

/**
 * Builds queries that count their own runs, so a test observes a rerun from outside the graph. Two queries of one
 * bench with the same name are the same key.
 */
class QueryBench {
    private val runs = ConcurrentHashMap<String, AtomicInteger>()

    fun <T> query(
        name: String,
        recovery: ((Set<GraphKey<*>>) -> T)? = null,
        body: QueryReads<Cells>.() -> T,
    ): Query<Cells, T> = Probe(name, this, recovery, body)

    /** How often [query] ran its compute, in every graph and fork that read it. */
    fun runs(query: Query<Cells, *>): Int = runs[(query as Probe<*>).name]?.get() ?: 0

    /**
     * Queries `chain-0` to `chain-<length - 1>`: the first reads [bottom] (absent reads 0), each next one adds 1 to the
     * one before it. [step] runs inside each query before its read, so a test can give every level a cost of its own.
     */
    fun chain(
        length: Int,
        bottom: Cell,
        step: (Int) -> Unit = {},
    ): List<Query<Cells, Int>> {
        val chain = ArrayList<Query<Cells, Int>>(length)
        repeat(length) { level ->
            val below = chain.lastOrNull()
            chain +=
                query("chain-$level") {
                    step(level)
                    if (below == null) read(bottom) ?: 0 else read(below) + 1
                }
        }
        return chain
    }

    /**
     * Queries `link-0` to `link-<length - 1>`, each adding 1 to the one before it. `link-0` reads [closer] and, while it
     * is 1, the last link, which closes the chain into one cycle whose members recover to -1; otherwise it is 0.
     */
    fun closableChain(
        length: Int,
        closer: Cell,
    ): List<Query<Cells, Int>> {
        val chain = ArrayList<Query<Cells, Int>>(length)
        repeat(length) { level ->
            chain +=
                query("link-$level", recovery = { -1 }) {
                    when {
                        level > 0 -> read(chain[level - 1]) + 1
                        read(closer) == 1 -> read(chain.last()) + 1
                        else -> 0
                    }
                }
        }
        return chain
    }

    private class Probe<T>(
        val name: String,
        private val bench: QueryBench,
        private val recovery: ((Set<GraphKey<*>>) -> T)?,
        private val body: QueryReads<Cells>.() -> T,
    ) : Query<Cells, T> {
        context(reads: QueryReads<Cells>)
        override fun compute(): T {
            bench.runs.computeIfAbsent(name) { AtomicInteger() }.incrementAndGet()
            return reads.body()
        }

        override fun onCycle(members: Set<GraphKey<*>>): T = recovery?.invoke(members) ?: super.onCycle(members)

        override fun equals(other: Any?): Boolean = other is Probe<*> && other.name == name && other.bench === bench

        override fun hashCode(): Int = name.hashCode()

        override fun toString(): String = name
    }
}

/**
 * Reads [key], answering [fallback] when it fails with a [ProbeFailure], as the interpreter answers a provider's
 * failure. Graph control flow passes through.
 */
fun <T> QueryReads<Cells>.readOr(
    key: GraphKey<T>,
    fallback: T,
): T = runCatching { read(key) }.getOrElse { failure -> if (failure is ProbeFailure) fallback else throw failure }

fun cells(vararg values: Pair<String, Int>): Cells = mapOf(*values)

/** A query named [name] that reads cell `a`, absent reading 0, and holds at [gate] on its first run only. */
fun QueryBench.heldOnFirstRun(
    name: String,
    gate: Gate,
): Query<Cells, Int> {
    lateinit var held: Query<Cells, Int>
    held =
        query(name) {
            val value = read(Cell("a")) ?: 0
            if (runs(held) == 1) gate.hold()
            value
        }
    return held
}

/** Reads [key] at the graph's current revision. */
fun <E, T> TrackedGraph<E>.read(key: GraphKey<T>): T = pin(GraphWork()).read(key)

/** The cells the graph is at now. */
@OptIn(UntrackedEnvironment::class)
val TrackedGraph<Cells>.cells: Cells get() = pin(GraphWork()).environment

/** Advances to the current cells with [values] applied, counting the marking on [work]; a null value removes the cell. */
fun TrackedGraph<Cells>.change(
    vararg values: Pair<String, Int?>,
    work: GraphWork = GraphWork(),
) {
    advance(cells.with(*values), values.map { Cell(it.first) }.toSet(), work)
}

/** Advances to the current cells with [values] applied as changed rows of [CellTable], counting the marking on [work]. */
fun TrackedGraph<Cells>.changeRows(
    vararg values: Pair<String, Int?>,
    work: GraphWork = GraphWork(),
) {
    advance(cells.with(*values), values.map { row(it.first) }.toSet(), work)
}

/** A fork at the current cells with [values] applied as changed rows of [CellTable]. */
fun TrackedGraph<Cells>.forkRows(vararg values: Pair<String, Int?>): TrackedGraph<Cells> =
    fork(cells.with(*values), values.map { row(it.first) }.toSet())

/** A fork at the current cells with [values] applied as its overlay. */
fun TrackedGraph<Cells>.forkWith(vararg values: Pair<String, Int?>): TrackedGraph<Cells> =
    fork(cells.with(*values), values.map { Cell(it.first) }.toSet())

/** What [key] is at [environment], computed by a graph that has never seen anything else. */
fun <T> freshComputation(
    environment: Cells,
    key: GraphKey<T>,
): T = TrackedGraph(environment).read(key)

/**
 * Changes rows named by [names] at random, forks the graph, reads [parts] in the base and the fork in any order, merges
 * the fork and changes rows again, forks again while the base and the fork both change rows, forks once more and merges
 * that fork after it staged several changes while the base read, and checks after each step that every part read
 * equals a fresh computation.
 */
fun agreesWithFreshComputation(
    random: Random,
    names: List<String>,
    parts: List<GraphKey<*>>,
) {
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
    if (random.nextBoolean()) outcomes(graph) shouldBe fresh(graph)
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
    // A second fork while the base commits and the fork stages its own changes, in any interleaving.
    val staging = graph.forkRows(*changes().toTypedArray())
    repeat(6) {
        when (random.nextInt(3)) {
            0 -> {
                graph.changeRows(*changes().toTypedArray())
            }

            1 -> {
                staging.changeRows(*changes().toTypedArray())
            }

            else -> {}
        }
        repeat(2) {
            val reader = if (random.nextBoolean()) graph else staging
            val some = readers.filter { random.nextInt(3) == 0 }
            some.associateWith { reader.read(it) } shouldBe some.associateWith { freshComputation(reader.cells, it) }
        }
    }
    outcomes(staging) shouldBe fresh(staging)
    // A last fork that stages several changes while only the base reads, which then merges onto what the base read.
    val last = graph.forkRows(*changes().toTypedArray())
    repeat(4) {
        if (random.nextBoolean()) last.changeRows(*changes().toTypedArray())
        val reader = if (random.nextBoolean()) graph else last
        val some = readers.filter { random.nextInt(3) == 0 }
        some.associateWith { reader.read(it) } shouldBe some.associateWith { freshComputation(reader.cells, it) }
    }
    graph.merge(last) shouldBe true
    outcomes(graph) shouldBe fresh(graph)
    graph.changeRows(*changes().toTypedArray())
    outcomes(graph) shouldBe fresh(graph)
}

private fun Cells.with(vararg values: Pair<String, Int?>): Cells =
    toMutableMap().apply {
        values.forEach { (name, value) -> if (value == null) remove(name) else put(name, value) }
    }

/**
 * Holds one thread at a point until the test opens it, so a test can change the graph while a run is in flight. Every
 * wait gives up after ten seconds, so a broken graph fails the test instead of hanging it.
 */
class Gate {
    private val reached = CountDownLatch(1)
    private val opened = CountDownLatch(1)

    /** Called by the held thread: marks the point as reached and waits until the gate opens. */
    fun hold() {
        reached.countDown()
        check(opened.await(WAIT_SECONDS, TimeUnit.SECONDS)) { "The gate was never opened" }
    }

    fun awaitHeld() {
        check(reached.await(WAIT_SECONDS, TimeUnit.SECONDS)) { "No thread reached the gate" }
    }

    fun open() {
        opened.countDown()
    }

    private companion object {
        const val WAIT_SECONDS = 10L
    }
}

/** Runs [body] on a new thread with [stackBytes] of stack and returns its outcome, failures included. */
fun <T> onThread(
    stackBytes: Long = 0,
    body: () -> T,
): Result<T> {
    var outcome: Result<T>? = null
    val thread = Thread(null, { outcome = runCatching(body) }, "graph-test", stackBytes)
    thread.start()
    thread.join(TimeUnit.MINUTES.toMillis(1))
    check(!thread.isAlive) { "The thread did not finish within a minute" }
    return checkNotNull(outcome)
}

/**
 * A generated graph for properties: [queryCount] queries over [cellCount] cells. A query adds up what it reads: cells,
 * any query (so cycles come and go), reads that only happen while a cell is high, failures while a cell is high, and
 * reads of a query whose failure it catches. A cycle member recovers with a value of its own.
 */
class GeneratedGraph(
    random: Random,
    queryCount: Int = 8,
    cellCount: Int = 4,
) {
    private val bench = QueryBench()
    private val names = List(cellCount) { "c$it" }

    val queries: List<Query<Cells, Int>>

    init {
        val built = ArrayList<Query<Cells, Int>>(queryCount)
        val plans = List(queryCount) { index -> List(random.nextInt(1, 4)) { step(random, index, queryCount) } }
        plans.forEachIndexed { index, steps ->
            built +=
                bench.query("q$index", recovery = { -1_000 - index }) {
                    steps.sumOf { step -> step.run(this, built) }
                }
        }
        queries = built
    }

    /** Cells with random values, some of them absent. */
    fun cells(random: Random): Cells = names.filter { random.nextInt(4) != 0 }.associateWith { random.nextInt(4) }

    /** A graph at random cells after up to three random changes, read in full at each revision, so its memos span several revisions. */
    fun usedGraph(random: Random): TrackedGraph<Cells> {
        val graph = TrackedGraph(cells(random))
        repeat(random.nextInt(4)) {
            outcomes(graph)
            graph.change(*changes(random).toTypedArray())
        }
        outcomes(graph)
        return graph
    }

    /** One to three random changes, some of them removing a cell. */
    fun changes(random: Random): List<Pair<String, Int?>> =
        List(random.nextInt(1, 4)) { names.random(random) to random.nextInt(-1, 4).takeIf { it >= 0 } }

    /** What each query gives at the graph's revision, a failure as its class, read in [order] and listed by query. */
    fun outcomes(
        graph: TrackedGraph<Cells>,
        order: List<Int> = queries.indices.toList(),
    ): List<Any?> {
        val read = order.associateWith { index -> outcome(graph, index) }
        return queries.indices.map(read::getValue)
    }

    /** What the query at [index] gives at the graph's revision, a failure as its class. */
    fun outcome(
        graph: TrackedGraph<Cells>,
        index: Int,
    ): Any? = runCatching { graph.read(queries[index]) }.fold({ it }, { it::class })

    private fun step(
        random: Random,
        index: Int,
        queryCount: Int,
    ): Step {
        val cell = Cell(names.random(random))
        // Mostly lower queries, so most graphs are deep; sometimes any query, which closes cycles.
        val target = if (index > 0 && random.nextInt(3) != 0) random.nextInt(index) else random.nextInt(queryCount)
        return when (random.nextInt(5)) {
            0 -> Step.ReadCell(cell)
            1 -> Step.ReadQuery(target)
            2 -> Step.ReadWhileHigh(cell, target)
            3 -> Step.FailWhileHigh(cell)
            else -> Step.CatchFailure(target)
        }
    }

    private sealed interface Step {
        fun run(
            reads: QueryReads<Cells>,
            queries: List<Query<Cells, Int>>,
        ): Int

        data class ReadCell(
            val cell: Cell,
        ) : Step {
            override fun run(
                reads: QueryReads<Cells>,
                queries: List<Query<Cells, Int>>,
            ): Int = reads.read(cell) ?: 0
        }

        data class ReadQuery(
            val target: Int,
        ) : Step {
            override fun run(
                reads: QueryReads<Cells>,
                queries: List<Query<Cells, Int>>,
            ): Int = reads.read(queries[target])
        }

        data class ReadWhileHigh(
            val cell: Cell,
            val target: Int,
        ) : Step {
            override fun run(
                reads: QueryReads<Cells>,
                queries: List<Query<Cells, Int>>,
            ): Int = if ((reads.read(cell) ?: 0) >= 2) reads.read(queries[target]) else 0
        }

        data class FailWhileHigh(
            val cell: Cell,
        ) : Step {
            override fun run(
                reads: QueryReads<Cells>,
                queries: List<Query<Cells, Int>>,
            ): Int = if ((reads.read(cell) ?: 0) >= 2) throw ProbeFailure() else 1
        }

        data class CatchFailure(
            val target: Int,
        ) : Step {
            override fun run(
                reads: QueryReads<Cells>,
                queries: List<Query<Cells, Int>>,
            ): Int = reads.readOr(queries[target], fallback = -1)
        }
    }
}

/** A derived table that doubles each row of [CellTable]. */
data object Doubled : EachTable<Cells, String, Int, Int> {
    override val source = CellTable

    context(reads: QueryReads<Cells>)
    override fun derive(
        key: String,
        row: Int,
    ): Int = row * 2
}

/**
 * Forks a used graph, lets the fork stage changes while the base and the fork read queries in any interleaving, merges,
 * and checks that the base and the merged fork answer as fresh graphs, also after changes that follow.
 */
fun mergesAfterStaging(seed: Long) {
    val random = Random(seed)
    val generated = GeneratedGraph(random)
    val base = generated.usedGraph(random)
    if (random.nextBoolean()) base.change(*generated.changes(random).toTypedArray())
    val forked = base.forkWith(*generated.changes(random).toTypedArray())
    repeat(random.nextInt(4)) {
        if (random.nextBoolean()) forked.change(*generated.changes(random).toTypedArray())
        val order =
            generated.queries.indices
                .filter { random.nextInt(3) != 0 }
                .shuffled(random)
        for (index in order) {
            val graph = if (random.nextBoolean()) forked else base
            generated.outcome(graph, index) shouldBe generated.outcome(TrackedGraph(graph.cells), index)
        }
    }
    base.merge(forked) shouldBe true
    // The merged fork still answers its environment, read in any order with the base.
    val order = (generated.queries.indices.map { it to true } + generated.queries.indices.map { it to false }).shuffled(random)
    for ((index, fromFork) in order) {
        val graph = if (fromFork) forked else base
        generated.outcome(graph, index) shouldBe generated.outcome(TrackedGraph(graph.cells), index)
    }
    repeat(3) {
        base.change(*generated.changes(random).toTypedArray())
        generated.outcomes(base) shouldBe generated.outcomes(TrackedGraph(base.cells))
    }
}

/**
 * Makes several forks of one revision, reads them and the base in any interleaving, merges each in turn (only the first
 * takes effect, the base advances to the others), and checks the base against a fresh graph after each.
 */
fun mergesFirstOfMany(seed: Long) {
    val random = Random(seed)
    val generated = GeneratedGraph(random)
    val base = generated.usedGraph(random)
    if (random.nextBoolean()) base.change(*generated.changes(random).toTypedArray())
    val forks = List(random.nextInt(2, 5)) { base.forkWith(*generated.changes(random).toTypedArray()) }
    val order =
        (forks.indices.flatMap { fork -> generated.queries.indices.map { fork to it } } + generated.queries.indices.map { -1 to it })
            .filter { random.nextInt(3) != 0 }
            .shuffled(random)
    for ((fork, index) in order) {
        val graph = if (fork < 0) base else forks[fork]
        generated.outcome(graph, index) shouldBe generated.outcome(TrackedGraph(graph.cells), index)
    }
    forks.forEachIndexed { position, forked ->
        val merged = base.merge(forked)
        merged shouldBe (position == 0)
        if (!merged) base.advance(forked.cells, (base.cells.keys + forked.cells.keys).mapTo(hashSetOf()) { Cell(it) })
        generated.outcomes(base) shouldBe generated.outcomes(TrackedGraph(base.cells))
    }
    repeat(2) {
        base.change(*generated.changes(random).toTypedArray())
        generated.outcomes(base) shouldBe generated.outcomes(TrackedGraph(base.cells))
    }
}

/** Records what a graph's demand opened and closed, in order, so a test reads which inputs are demanded now. */
class DemandLog : DemandListener {
    private val now = LinkedHashSet<InputKey<*, *>>()
    private val openings = ArrayList<InputKey<*, *>>()
    private val closings = ArrayList<InputKey<*, *>>()

    override fun changed(
        opened: Set<InputKey<*, *>>,
        closed: Set<InputKey<*, *>>,
    ) {
        synchronized(this) {
            now += opened
            now -= closed
            openings += opened
            closings += closed
        }
    }

    /** The inputs demanded now. */
    val open: Set<InputKey<*, *>> get() = synchronized(this) { now.toSet() }

    /** Every input that opened, once per opening, in order. */
    val opened: List<InputKey<*, *>> get() = synchronized(this) { openings.toList() }

    /** Every input that closed, once per closing, in order. */
    val closed: List<InputKey<*, *>> get() = synchronized(this) { closings.toList() }
}
