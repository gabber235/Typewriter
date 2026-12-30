package com.typewritermc.engine.overrides

import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.EngineTime
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.answerOf
import com.typewritermc.events.CalendarSubscriber
import com.typewritermc.events.DeadlineSubscriber
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.VariableOverride
import com.typewritermc.events.VariableSubscriber
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.execution.AskedOverrides
import com.typewritermc.formula.execution.overriddenRows
import com.typewritermc.formula.execution.toldOf
import com.typewritermc.formula.execution.toldValues
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Thing
import com.typewritermc.identity.restsOn
import com.typewritermc.stored.KeepServerOn
import com.typewritermc.stored.LeaveOverrides
import com.typewritermc.stored.Refused
import com.typewritermc.stored.SERVER_ON_FOR
import com.typewritermc.stored.ServerRun
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.TellOverrides
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.ToldValue
import com.typewritermc.stored.TurnServerOff
import com.typewritermc.stored.Write
import com.typewritermc.types.toSkir
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentMap
import java.util.logging.Logger

/**
 * Tells the realm what the overrides on this server make of the variables its events are about, since the realm runs no
 * override itself. It tells everything once and then only what changes. What is about someone waits until the realm knows
 * them, and is told again once they have a new lifetime, because what was told went with the old one.
 */
internal class OverrideTelling(
    private val engine: Engine,
    private val graph: EngineGraph,
    private val submissions: Submissions,
    /** The lifetime the realm gave whoever is asked about, or null for one it does not know, and what that is after each change. */
    private val lifetimes: Flow<(Identity) -> String?>,
) : AutoCloseable {
    private val observing = graph.observe(ToldHere)
    private val made = MutableStateFlow<Made?>(null)

    /** Whether this server told anything, so that the realm has to know that it is still on. */
    @Volatile
    private var counts = false

    /** Works out again what there is to tell. Only the worker that works out live values calls it. */
    fun settle() {
        made.value = graph.read(ToldHere)
    }

    /** Tells it as one run of this server, until cancelled. What it told counts no longer after that. */
    suspend fun follow() {
        val server = ServerRun(engine, UUID.randomUUID().toString())
        val told = ConcurrentHashMap<Identity, Told>()
        counts = false
        try {
            coroutineScope {
                launch { stayOn(server) }
                combine(made.filterNotNull(), lifetimes, ::Pair).conflate().collect { (made, lifetimes) ->
                    tell(server, told, made, lifetimes)
                    counts = told.isNotEmpty()
                }
            }
        } finally {
            if (counts) withContext(NonCancellable) { submit(TurnServerOff(server)) }
        }
    }

    private suspend fun stayOn(server: ServerRun) =
        coroutineScope {
            while (isActive) {
                // Nobody waits for this. It only says that the server is still here.
                @Suppress("ForbiddenMethodCall/engineWaits")
                delay(SERVER_ON_FOR / 3)
                if (counts) submit(KeepServerOn(server))
            }
        }

    /** Tells how [made] differs from what was [told] before in the same [lifetimes]. */
    private suspend fun tell(
        server: ServerRun,
        told: ConcurrentMap<Identity, Told>,
        made: Made,
        lifetimes: (Identity) -> String?,
    ) {
        if (lifetimes(engine) == null) return

        /** The lifetimes that what is told of [row] goes with, or null while the realm does not know one of them. */
        fun during(row: Identity): List<String>? = (row.players + engine).map(lifetimes).takeIf { null !in it }?.filterNotNull()
        told.entries.removeIf { (row, said) -> row.players.all(made.players::contains) && during(row) != said.during }

        val listed = made.rows.values.flatMapTo(hashSetOf()) { it.orEmpty().keys }
        val unlisted = told.keys.filter { it !in listed && made.rows.getOrDefault(it.variable, emptyMap()) != null }
        val (left, over) = unlisted.partition { row -> row.players.any { it !in made.players } }
        val changed =
            made.rows.values
                .flatMap { it.orEmpty().entries }
                .mapNotNull { (row, values) -> values?.let { row to it } }
        told -= unlisted.toSet()
        val news =
            (changed.filter { (row, values) -> told[row]?.values != values } + over.map { it to emptyMap() })
                .mapNotNull { (row, values) -> during(row)?.let { row to Told(values, it) } }
        // What is about other players goes apart, so that one the realm does not know keeps nobody else back.
        for ((_, rows) in news.groupBy { (row) -> row.players }) {
            for (part in rows.chunked(TOLD_AT_ONCE)) {
                told += part.filter { (row) -> row in listed }
                submit(TellOverrides(server, part.map { (row, said) -> ToldOverrides(row, listOf(server), said.values) })) {
                    // The next change tells it again.
                    for ((row, said) in part) if (row in listed) told.remove(row, said) else told.putIfAbsent(row, said)
                }
            }
        }
        for ((_, rows) in left.groupBy { it.players }) submit(LeaveOverrides(server, rows))
    }

    private suspend fun submit(
        write: Write,
        refused: () -> Unit = {},
    ) = submissions.submit(write).onDecided { decision ->
        if (decision is Refused) {
            log.warning("The realm did not take what the overrides of this server do: ${decision.message}")
            refused()
        }
    }

    override fun close() = observing.close()

    private companion object {
        const val TOLD_AT_ONCE = 64
        val log: Logger = Logger.getLogger(OverrideTelling::class.java.name)
    }
}

/** The [values] told of a row, in the lifetimes [during] which that counts. */
private data class Told(
    val values: Map<String, ToldValue>,
    val during: List<String>,
)

private val Identity.variable: ResourceId get() = (this as Thing<*>).variable.toSkir()

private val Identity.players: Set<Protagonist> get() = restsOn.filterIsInstanceTo(linkedSetOf())

/**
 * What overrides here make of the rows of each variable the realm asks about, for the [players] this server has. Null is a
 * variable or a row that is not worked out yet.
 */
private data class Made(
    val players: Set<Protagonist>,
    val rows: Map<ResourceId, Map<Identity, Map<String, ToldValue>?>?>,
)

private data object ToldHere : Query<EngineState, Made> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Made {
        val players = reads.read(HeldSubjects).filterIsInstanceTo(linkedSetOf<Protagonist>())
        return Made(players, reads.read(AskedByRealm).associateWith { reads.read(ToldOf(it, players)) })
    }
}

private data class ToldOf(
    val variable: ResourceId,
    val players: Set<Protagonist>,
) : Query<EngineState, Map<Identity, Map<String, ToldValue>?>?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Identity, Map<String, ToldValue>?>? =
        known { overriddenRows(variable, players) { reads.read(EngineTime) } }
            ?.mapNotNull { toldOf(it) }
            ?.associateWith { reads.read(ToldAt(it)) }
}

/** What overrides make of the row [of] a variable, by the id of each field they change. */
private data class ToldAt(
    val of: Identity,
) : Query<EngineState, Map<String, ToldValue>?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<String, ToldValue>? = known { toldValues(of) { reads.read(EngineTime) } }
}

/** What [read] gives, or null while something it reads is not there yet and when a formula fails. The last answer counts so long. */
internal inline fun <T : Any> known(read: () -> T): T? {
    val answer =
        try {
            answerOf(read)
        } catch (_: FailedEvaluation) {
            return null
        }
    return (answer as? RuleAnswer.Ready)?.value
}

/** The variables with an override that something the realm runs follows or asks about: an event, or the condition of its book. */
private data object AskedByRealm : Query<EngineState, Set<ResourceId>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<ResourceId> {
        val overridden =
            reads.read(EntriesOf(VariableOverride::class, null)).mapTo(hashSetOf()) {
                (it.entry as VariableOverride<*>).variable.target.toSkir()
            }
        if (overridden.isEmpty()) return emptySet()
        val events = listOf(VariableSubscriber::class, DeadlineSubscriber::class, CalendarSubscriber::class)
        val run = events.flatMap { reads.read(EntriesOf(it, null)) }
        val asking = run.map { it.id.resource.toSkir() } + run.mapNotNull { it.book?.resource?.toSkir() }
        val asked =
            asking.distinct().flatMap { reads.read(FormulasOf(it)) }.flatMap { site ->
                reads.read(AskedOverrides(site.at, savedAlone = site.changes))
            }
        val followed =
            run.mapNotNull {
                when (val entry = it.entry) {
                    is VariableSubscriber<*> -> entry.variable.target.toSkir()
                    is DeadlineSubscriber<*> -> entry.variable.target.toSkir()
                    else -> null
                }
            }
        return (followed + asked).filterTo(linkedSetOf()) { it in overridden }
    }
}
