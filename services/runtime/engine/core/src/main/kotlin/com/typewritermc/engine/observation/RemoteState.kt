package com.typewritermc.engine.observation

import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import java.time.Instant

/** The run of an engine that wrote a row, under the service the broker let write it. */
internal data class RowWriter(
    val engine: EngineId,
    val activation: String,
    val service: String,
)

/** How far an engine is with the publication its realm selected. */
sealed interface ContentReport {
    data object Idle : ContentReport

    data object Waiting : ContentReport

    data class Active(
        val publication: String,
    ) : ContentReport

    data class Failed(
        val message: String,
    ) : ContentReport
}

/** What one run of an engine says it can answer. */
internal data class RemoteEngine(
    val writer: RowWriter,
    val values: Set<String>,
    val events: Set<String>,
    val content: ContentReport,
)

internal data class RemoteInterest(
    val writer: RowWriter,
    val wanted: Wanted,
    val watches: Set<String>,
)

/** One answer to a want, made under the holds in [claims] of which the newest began at [connected]. */
internal data class RemoteAnswer(
    val writer: RowWriter,
    val claims: Map<Session, String>,
    val connected: Instant,
    val told: Told,
)

internal sealed interface Told {
    data class Present(
        val value: Live,
        val since: Instant,
    ) : Told

    data object Absent : Told

    /** The engine holds whom the want is about and has nothing that produces it. */
    data object Unproduced : Told

    /** There is a value that has no form outside its engine. */
    data object Unportable : Told

    /** Everything that held when the watch began was told before. */
    data object Complete : Told

    data class Following(
        val watches: Set<String>,
    ) : Told
}

/** The answers to one want once its follow caught up. */
internal sealed interface Mirrors {
    /** The want names something no other engine could read. */
    data object Unportable : Mirrors

    data class Rows(
        val rows: Map<String, RemoteAnswer>,
    ) : Mirrors
}

/** The realm's observations bucket as this engine follows it, each row by its key. This run's own rows are not in it. */
@ConsistentCopyVisibility
data class RemoteState internal constructor(
    /** When this run started, which is since when a value of the engine itself holds. */
    internal val started: Instant,
    /** The events this engine lets others observe. */
    internal val shared: Set<String>,
    /** Whether this engine hears of changes. What it knew when it stopped hearing is no answer. */
    internal val reachable: Boolean = true,
    internal val engines: Map<String, RemoteEngine>? = null,
    internal val interests: Map<String, RemoteInterest> = emptyMap(),
    internal val mirrors: Map<Wanted, Mirrors> = emptyMap(),
)

/** Whether this engine can reach others at all, fixed for a deployment. */
internal data object Reaches : InputKey<EngineState, Boolean> {
    override fun read(environment: EngineState): Boolean = environment.remote != null
}

internal data object EngineRows : InputKey<EngineState, Map<String, RemoteEngine>> {
    override fun read(environment: EngineState): Map<String, RemoteEngine> =
        environment.remote?.takeIf { it.reachable }?.engines ?: throw NotLoaded("The engines of the realm")
}

internal data object InterestRows : InputKey<EngineState, Map<String, RemoteInterest>> {
    override fun read(environment: EngineState): Map<String, RemoteInterest> = environment.remote?.interests.orEmpty()
}

/** What the others answer to [wanted]. Reading it is what asks them. */
internal data class MirrorsOf(
    val wanted: Wanted,
) : InputKey<EngineState, Mirrors> {
    override fun read(environment: EngineState): Mirrors =
        environment.remote?.mirrors?.get(wanted) ?: throw NotLoaded("What other engines say of $wanted")
}

/**
 * The other engines that run now, by their run. An engine that two services claim to be is none: nothing tells which of
 * them it is, so no row of either is believed.
 */
internal data object RemoteEngines : Query<EngineState, Map<String, RemoteEngine>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<String, RemoteEngine> {
        val here = reads.read(ThisEngine).id
        return reads
            .read(EngineRows)
            .values
            .filter { it.writer.engine != here }
            .groupBy { it.writer.engine }
            .values
            .filter { rows -> rows.distinctBy { it.writer.service }.size == 1 }
            .flatten()
            .associateBy { it.writer.activation }
    }
}

/** Whether this row was written by the run it names, as that run's own producer row says. */
internal fun RowWriter.isKnownIn(engines: Map<String, RemoteEngine>): Boolean = engines[activation]?.writer == this

/** What running engines want, with the watches of each. */
internal data object RemoteInterests : Query<EngineState, Map<Wanted, List<RemoteInterest>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Wanted, List<RemoteInterest>> {
        val rows = reads.read(InterestRows)
        if (rows.isEmpty()) return emptyMap()
        val engines = reads.read(RemoteEngines)
        return rows.values.filter { it.writer.isKnownIn(engines) }.groupBy { it.wanted }
    }
}

/** Whom other engines observe the shared event class [event] about. */
internal data class ObservedSubjects(
    val event: String,
) : Query<EngineState, Set<Identity>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<Identity> =
        reads
            .read(RemoteInterests)
            .keys
            .filterIsInstance<Wanted.Events>()
            .filter { it.event == event }
            .mapTo(linkedSetOf()) { it.subject }
}
