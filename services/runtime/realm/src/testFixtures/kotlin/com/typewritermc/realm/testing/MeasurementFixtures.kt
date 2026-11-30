package com.typewritermc.realm.testing

import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.types.integer
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import java.lang.management.ManagementFactory
import javax.management.ObjectName
import kotlin.time.Duration
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.measureTime
import kotlin.time.measureTimedValue

/*
 * The seeded realm measurement: realms of the sizes the layer's gates are written for, and what one commit on them
 * costs. It measures and prints; SeededRealmMeasurement asserts the gates on what it measures.
 */

/** How many plain names, formula holders and content holders a seeded realm holds. */
data class SeededSize(
    val names: Int,
    val holders: Int,
    val contentHolders: Int,
)

/**
 * What commits cost on one seeded realm, [RUNS] of each: value edits of a name three formulas read, elements added to
 * the shared page, renamed and removed, which no formula names, and value edits after one and after twenty unrelated
 * formulas broke.
 */
data class SeededCosts(
    val size: SeededSize,
    val valueEdits: List<CommitCost>,
    val added: List<CommitCost>,
    val renamed: List<CommitCost>,
    val removed: List<CommitCost>,
    val oneBroken: List<CommitCost>,
    val twentyBroken: List<CommitCost>,
) {
    /** The graph work one broken formula adds to a value edit, from the medians of the runs. */
    val extraForOne: Long get() = oneBroken.medianWork() - valueEdits.medianWork()

    /** The graph work twenty broken formulas add to a value edit, from the medians of the runs. */
    val extraForTwenty: Long get() = twentyBroken.medianWork() - valueEdits.medianWork()

    override fun toString(): String =
        "$size: median graph work per value edit ${valueEdits.medianWork()}, added element ${added.medianWork()}, " +
            "renamed element ${renamed.medianWork()}, removed element ${removed.medianWork()}; " +
            "median reply bytes per value edit ${valueEdits.medianReplyBytes()}, added element ${added.medianReplyBytes()}; " +
            "value edit with one broken formula ${oneBroken.medianWork()}, with twenty ${twentyBroken.medianWork()}; " +
            "extra for one $extraForOne, for twenty $extraForTwenty"
}

/**
 * Seeds a realm of [size] with hooks, then measures value edits of its last name, elements added to its one shared
 * page, renamed and removed, and value edits after one formula breaks and after nineteen more break; neither the
 * elements nor the broken formulas are named by any formula, and the broken formulas read none of the edited name.
 * Prints each commit.
 */
suspend fun measureSeeded(size: SeededSize): SeededCosts {
    lateinit var costs: SeededCosts
    withSetup(seededWorkload(size.names, size.holders, size.contentHolders), catalog = hookCatalog()) { seeded ->
        val edited = seeded.named("n${size.names - 1}")

        suspend fun edits(
            label: String,
            from: Int,
        ) = (from until from + RUNS).map { value -> measuredCommit("$size $label", setVar(edited, intUse, plain(value))).also(::println) }

        println("$size seeded: ${startMeasuring()}")
        edits("warm up", 0)
        val valueEdits = edits("value edit", 100)
        val elements = mutableListOf<ResourceId>()
        val added =
            (0 until RUNS).map { index ->
                val creation = createEntry("added_$index")
                elements += creation.id
                measuredCommit("$size added element", creation.edit).also(::println)
            }
        val renamed =
            elements.mapIndexed { index, element ->
                measuredCommit("$size renamed element", rename(element, "moved_$index")).also(::println)
            }
        val removed = elements.map { element -> measuredCommit("$size removed element", delete(element)).also(::println) }
        println(measuredCommit("$size break one", setFormula(seeded.named("f0"), "missing_0 + 1")))
        val oneBroken = edits("one broken formula", 200)
        val nineteen = (1..19).map { setFormula(seeded.named("f$it"), "missing_$it + 1") }
        println(measuredCommit("$size break nineteen more", *nineteen.toTypedArray()))
        val twentyBroken = edits("twenty broken formulas", 300)
        costs = SeededCosts(size, valueEdits, added, renamed, removed, oneBroken, twentyBroken).also(::println)
    }
    return costs
}

/**
 * The live heap a seeded realm of [size] kept after each round of churn: [perRound] elements added to its shared page,
 * one commit each, then deleted in one commit, its check pass settled. The first entry is after a warm up round, so the
 * rest show what each round kept that nothing reaches any more.
 */
data class ChurnCosts(
    val size: SeededSize,
    val perRound: Int,
    val retainedBytes: List<Long>,
) {
    /** The live heap one round kept, on average over the rounds after the warm up. */
    val bytesPerRound: Long get() = (retainedBytes.last() - retainedBytes.first()) / (retainedBytes.size - 1)

    override fun toString(): String =
        "$size churn of $perRound elements: retained bytes per round ${retainedBytes.joinToString()}, $bytesPerRound bytes kept per round"
}

/**
 * Seeds a realm of [size], runs a warm up round and [rounds] rounds of churn on its shared page, and measures the live
 * heap after each, with the recorded telemetry cleared so only the realm counts. Prints each round.
 */
suspend fun measureChurn(
    size: SeededSize,
    rounds: Int,
    perRound: Int,
): ChurnCosts {
    lateinit var costs: ChurnCosts
    withSetup(seededWorkload(size.names, size.holders, size.contentHolders), catalog = hookCatalog()) {
        println("$size churn: ${startMeasuring()}")
        val stored = resources.keys.toSet()

        suspend fun round(round: Int): Long {
            val elements =
                (0 until perRound).map { index ->
                    val creation = createEntry("churn_${round}_$index")
                    commit(creation.edit).shouldBeCommitted()
                    creation.id
                }
            commit(prepare(elements.map(::delete))).shouldBeCommitted()
            checks.drain()
            check(resources.keys == stored) { "A churn round must leave the realm's resources as it found them." }
            telemetry.clear()
            return liveHeapBytes().also { println("$size churn round $round retained $it bytes") }
        }
        costs = ChurnCosts(size, perRound, (0..rounds).map { round(it) }).also(::println)
    }
    return costs
}

/** How many value edits each stage measures; the gates read their median. */
private const val RUNS = 5

/**
 * [names] plain Definitions `n<i>`; [holders] formulas `f<i>` that each name three of them through provider
 * functions and the catalog type Int; the record type Gold under an alias chain three deep; and [contentHolders]
 * Definitions `c<i>` whose type is the end of that chain, so every check of their values resolves content ids through
 * all three.
 */
fun seededWorkload(
    names: Int = 1000,
    holders: Int = 1000,
    contentHolders: Int = 200,
): Setup<FormulaPage> =
    setup("seeded-measurement") {
        formulaPage {
            repeat(names) { definition("n$it", intUse, it) }
            repeat(holders) { i ->
                val (a, b, c) = listOf(i, i * 7 + 1, i * 13 + 2).map { it % names }
                formula("f$i", intUse, "let none: List<Int> = emptyList()\nlet x: Int = n$a.plus(n$b)\nx.times(2) + n$c")
            }
            val gold = customType("Gold") { field("gold", intUse) }
            val first = alias("amount_0", fieldKey(gold))
            val second = alias("amount_1", fieldKey(first))
            val third = alias("amount_2", fieldKey(second))
            repeat(contentHolders) { i ->
                definition("c$i", plainType(fieldKey(third))) {
                    recordValue(
                        it,
                        "gold" to DataValue.integer(i.toLong()),
                    )
                }
            }
        }
    }

/** What one commit cost on a seeded realm, with the check pass that followed it. */
data class CommitCost(
    val label: String,
    val commit: Duration,
    /** From the commit reply until the findings are ready; near zero when the checks finished during the commit. */
    val pass: Duration,
    val graphReads: Duration,
    val replyBytes: Int,
    /** The part of [replyBytes] that is the reply's finding sets; the rest is the saved state's resources and links. */
    val findingBytes: Int,
    val evidence: Int,
    val hints: Int,
    /** The graph work of the commit's binding and view install, as the realm's telemetry counts it. */
    val commitWork: GraphWork.Counts,
    /** The graph work of the check pass the commit started, as the realm's telemetry counts it. */
    val passWork: GraphWork.Counts,
    /** The graph work of judging the reply's finding sets, printed only: its gate belongs with the reply's rebuild. */
    val replyWork: GraphWork.Counts = GraphWork.Counts(),
    /** Where the commit's and the pass's graph work went: steps per kind of query, the largest first. */
    val workByQuery: List<Pair<String, Long>> = emptyList(),
) {
    /** The graph work the commit's binding, view install and check pass caused; the reply's is apart in [replyWork]. */
    val work: GraphWork.Counts get() = commitWork + passWork

    override fun toString(): String =
        "$label: commit $commit, pass $pass, graph reads during commit $graphReads, reply $replyBytes bytes " +
            "(findings $findingBytes, saved state ${replyBytes - findingBytes}), " +
            "evidence held $evidence, hints $hints, " +
            "graph work ${work.total} (commit $commitWork, pass $passWork), reply graph work ${replyWork.total}, " +
            "most work on ${workByQuery.take(TOP_QUERIES).joinToString { (query, steps) -> "$query $steps" }}"
}

/** How many kinds of query a commit's printed cost names. */
private const val TOP_QUERIES = 8

/**
 * Starts the realm's checks with replies that carry their findings, as a running Realm does, settles them, and says
 * how long that first pass took and what it found.
 */
internal suspend fun RealmFixture.startMeasuring(): String {
    findings = checks::findings
    val pass = measureTime { checks.drain() }
    val sets = checks.findings()
    val codes = sets.flatMap { it.findings }.groupingBy { it.code }.eachCount()
    return "cold pass $pass, finding sets ${sets.size}, evidence held ${sets.sumOf { it.evidence.size }}, findings $codes"
}

/** Commits [intents] as one edit that must commit, waits for the check pass it starts, and measures both. */
internal suspend fun RealmFixture.measuredCommit(
    label: String,
    vararg intents: EditIntent,
): CommitCost = measuredCommit(label, prepare(intents.toList()))

/** Commits [edit], which must commit, waits for the check pass it starts, and measures both. */
internal suspend fun RealmFixture.measuredCommit(
    label: String,
    edit: PreparedEdit,
): CommitCost {
    val bindingBefore = bindingNanos.get()
    val hintsBefore = hints
    val commitBefore = workCounted(COMMIT_WORK)
    val passBefore = workCounted(PASS_WORK)
    val replyBefore = workCounted(REPLY_WORK)
    val byQueryBefore = workByQuery(COMMIT_WORK + PASS_WORK)
    val (reply, commit) = measureTimedValue { commit(edit) }
    val saved = reply.shouldBeCommitted()
    val pass = measureTime { checks.drain() }
    val sets = checks.findings()
    return CommitCost(
        label = label,
        commit = commit,
        pass = pass,
        graphReads = (bindingNanos.get() - bindingBefore).nanoseconds,
        replyBytes =
            CommitPreparedEditResponse.serializer
                .toJsonCode(reply)
                .encodeToByteArray()
                .size,
        findingBytes =
            saved.findings.sumOf {
                FindingSet.serializer
                    .toJsonCode(it)
                    .encodeToByteArray()
                    .size
            },
        evidence = sets.sumOf { it.evidence.size },
        hints = hints - hintsBefore,
        commitWork = workCounted(COMMIT_WORK) - commitBefore,
        passWork = workCounted(PASS_WORK) - passBefore,
        replyWork = workCounted(REPLY_WORK) - replyBefore,
        workByQuery =
            workByQuery(COMMIT_WORK + PASS_WORK)
                .map { (query, steps) -> query to steps - byQueryBefore[query].orZero() }
                .filter { it.second > 0 }
                .sortedByDescending { it.second },
    )
}

/** Every step the realm's [operations] took on the graph so far, per kind of query, as its telemetry counts it. */
private fun RealmFixture.workByQuery(operations: Set<String>): Map<String, Long> =
    telemetry
        .counts("typewriter.realm.graph_work", listOf("realm.operation", "query.kind"))
        .filterKeys { (operation, _) -> operation in operations }
        .entries
        .groupBy({ (key, _) -> key[1].orEmpty() }, { it.value })
        .mapValues { (_, steps) -> steps.sum() }

private fun Long?.orZero(): Long = this ?: 0

/** The operations of a commit this layer gates: binding its names and installing its view. */
private val COMMIT_WORK = setOf("commit.judge", "commit.bind", "view.install")

/**
 * The operation that judges the findings of a commit's reply. It judges every stored finding set on every reply, so it
 * grows with the realm until the reply is rebuilt; its gate moves there with the reply byte gates.
 */
private val REPLY_WORK = setOf("commit.reply")

/** The operation of the check pass a commit starts. */
private val PASS_WORK = setOf("checks.pass")

/** What the realm's [operations] did on the graph so far, as its telemetry counts it. */
private fun RealmFixture.workCounted(operations: Set<String>): GraphWork.Counts {
    val sums = telemetry.counts("typewriter.realm.graph_work", listOf("realm.operation", "graph.work"))

    fun kind(name: String) = sums.filterKeys { (operation, kind) -> operation in operations && kind == name }.values.sum()

    return GraphWork.Counts(
        computed = kind("computed"),
        cleaned = kind("cleaned"),
        dirtied = kind("dirtied"),
        walked = kind("walked"),
        read = kind("read"),
    )
}

/** Every graph step the realm took while [block] ran, in [operation] or over every operation, as its telemetry counts it. */
internal suspend fun RealmFixture.graphWorkOf(
    operation: GraphOperation? = null,
    block: suspend () -> Unit,
): Long {
    fun total() =
        telemetry
            .counts("typewriter.realm.graph_work", listOf("realm.operation", "graph.work"))
            .filterKeys { (name, _) -> operation == null || name == operation.label }
            .values
            .sum()
    val before = total()
    block()
    return total() - before
}

/** The median graph work of these commits, so one run that met a cold cache does not move a gate. */
fun List<CommitCost>.medianWork(): Long = map { it.work.total }.sorted()[size / 2]

/** The median graph work these commits spent on the given [kinds] of query. */
fun List<CommitCost>.medianWorkOn(kinds: Set<String>): Long =
    map { cost -> cost.workByQuery.filter { (kind, _) -> kind in kinds }.sumOf { (_, steps) -> steps } }.sorted()[size / 2]

/**
 * The kinds of query that say what names mean: the hooks, the lookups, the rows of what the hooks said, and the entries
 * and rows of the indexes over them.
 */
val NAME_KINDS =
    setOf("DynamicOf", "NameAt", "RowOf(ScopeSaid)") +
        listOf("ScopeNames", "ScopeHolders", "ScopeIncludes", "HookFailures").flatMap { listOf("EntriesOf($it)", "IndexRow($it)") }

/** The median size of these commits' replies. */
fun List<CommitCost>.medianReplyBytes(): Int = map { it.replyBytes }.sorted()[size / 2]

private operator fun GraphWork.Counts.minus(other: GraphWork.Counts) =
    GraphWork.Counts(
        computed - other.computed,
        cleaned - other.cleaned,
        dirtied - other.dirtied,
        walked - other.walked,
        read - other.read,
    )

private operator fun GraphWork.Counts.plus(other: GraphWork.Counts) =
    GraphWork.Counts(
        computed + other.computed,
        cleaned + other.cleaned,
        dirtied + other.dirtied,
        walked + other.walked,
        read + other.read,
    )

/** Every step together. */
private val GraphWork.Counts.total: Long get() = computed + cleaned + dirtied + walked + read

/** The live heap in bytes after a full collection: the total of a class histogram, which collects first. */
internal fun liveHeapBytes(): Long {
    val histogram =
        ManagementFactory.getPlatformMBeanServer().invoke(
            ObjectName("com.sun.management:type=DiagnosticCommand"),
            "gcClassHistogram",
            arrayOf<Any>(emptyArray<String>()),
            arrayOf(Array<String>::class.java.name),
        ) as String
    val total = histogram.lineSequence().first { it.trimStart().startsWith("Total") }
    return total.trim().split(Regex("\\s+"))[2].toLong()
}
