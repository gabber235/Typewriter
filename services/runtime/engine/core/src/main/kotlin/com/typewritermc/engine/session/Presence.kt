package com.typewritermc.engine.session

import com.typewritermc.engine.values.ClaimedSessions
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.services.libs.communicator.kv.LeaseClaim
import com.typewritermc.services.libs.communicator.kv.LeaseState

/**
 * A session this engine claims: the instant it connected, and what the write that began the key's current life found
 * under it, null until that write landed.
 */
typealias SessionClaim = LeaseClaim<SessionValue>

/** One change the reader half of the sessions bucket reports about a followed protagonist. */
sealed interface PresenceChange {
    /** [session]'s key holds [entry]. */
    data class Put(
        val session: Session,
        val entry: SessionEntry,
    ) : PresenceChange

    /** [session]'s key is gone; [last] is the last entry the follow saw under it, so a vacant one names who left it. */
    data class Ended(
        val session: Session,
        val last: SessionEntry,
    ) : PresenceChange

    /** Every session of [protagonist] alive when its follow began was reported; what follows happened later. */
    data class Caught(
        val protagonist: Protagonist,
    ) : PresenceChange
}

/**
 * The engines holding [subject] now: for a session the engine holding its key, for a protagonist those holding any of
 * its sessions, for an engine that engine. A vacant session has no holder. This engine counts while it claims the
 * session, known without the broker; another engine counts from the followed sessions, so until its protagonist's
 * follow caught up the read has no answer ([com.typewritermc.engine.values.NotLoaded]).
 */
data class HoldersOf(
    val subject: Identity,
) : Query<EngineState, Set<EngineId>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<EngineId> {
        val engine = reads.read(ThisEngine).id
        val held = reads.read(HeldSubjects)
        return when (subject) {
            is Engine -> {
                setOf(subject.id)
            }

            is Session -> {
                val followed = reads.read(FollowedSessions(subject.protagonist))[subject.id]?.holder
                setOfNotNull(followed?.takeIf { it != engine }, engine.takeIf { subject in held })
            }

            is Protagonist -> {
                val followed = reads.read(FollowedSessions(subject)).values.mapNotNullTo(linkedSetOf()) { it.holder }
                (followed - engine) + listOfNotNull(engine.takeIf { subject in held })
            }
        }
    }
}

/**
 * Whether [subject] is online: a session while its key lives, held or vacant; a protagonist while it has one; an engine
 * always. A subject this engine claims is online without the broker; any other is read from the followed sessions, so
 * until its protagonist's follow caught up the read has no answer ([com.typewritermc.engine.values.NotLoaded]).
 */
data class Online(
    val subject: Identity,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean =
        when (subject) {
            is Engine -> true
            is Session -> subject in reads.read(HeldSubjects) || subject.id in reads.read(FollowedSessions(subject.protagonist))
            is Protagonist -> subject in reads.read(HeldSubjects) || reads.read(FollowedSessions(subject)).isNotEmpty()
        }
}

/** Whether this entry names [engine]: as its holder, or as the last holder of a vacant key. */
internal fun SessionEntry.names(engine: EngineId): Boolean =
    when (val state = state) {
        is LeaseState.Held -> state.holder == engine
        is LeaseState.Vacant -> state.last == engine
    }

/** The sessions of one protagonist as its follow reports them, by session id. */
internal typealias FollowedRows = Map<SessionId, SessionEntry>

/**
 * The reader half's follow, as the engine graph's demand drives it. [followed] is what to follow: the protagonists whose
 * sessions the graph demands. Protagonists opened at one revision of the graph load together: their rows are set in one
 * advance once every one of their follows caught up, so a reader that met several of them reruns once. A protagonist closed is no
 * longer followed and its rows go, so a later follow starts over with no answer until it catches up again.
 */
internal class PresenceFollow {
    val followed = kotlinx.coroutines.flow.MutableStateFlow<Set<Protagonist>>(emptySet())
    private val loading = HashMap<Protagonist, MutableMap<SessionId, SessionEntry>>()
    private val batches = ArrayList<Batch>()

    /** The graph demands [protagonists] at [revision]: follow them, loading with the others opened at that revision. */
    @Synchronized
    fun open(
        protagonists: Set<Protagonist>,
        revision: Long,
    ) {
        val fresh = protagonists - followed.value
        if (fresh.isEmpty()) return
        fresh.forEach { loading[it] = LinkedHashMap() }
        val batch = batches.firstOrNull { it.revision == revision } ?: Batch(revision).also { batches += it }
        batch.members += fresh
        batch.waiting += fresh
        followed.value += fresh
    }

    /** The graph no longer demands [protagonists]: what to set, their rows gone and any batch they held up loaded. */
    @Synchronized
    fun close(protagonists: Set<Protagonist>): Map<Protagonist, FollowedRows?> {
        followed.value -= protagonists
        protagonists.forEach { loading.remove(it) }
        val changes = LinkedHashMap<Protagonist, FollowedRows?>()
        protagonists.forEach { changes[it] = null }
        batches.forEach {
            it.members -= protagonists
            it.waiting -= protagonists
        }
        changes += loaded()
        return changes
    }

    /** What [change] sets, given the rows [current] holds; nothing while its protagonist's batch still loads. */
    @Synchronized
    fun apply(
        change: PresenceChange,
        current: Map<Protagonist, FollowedRows>,
    ): Map<Protagonist, FollowedRows?> =
        when (change) {
            is PresenceChange.Put -> {
                edit(change.session.protagonist, current) { it[change.session.id] = change.entry }
            }

            is PresenceChange.Ended -> {
                edit(change.session.protagonist, current) { it.remove(change.session.id) }
            }

            is PresenceChange.Caught -> {
                batches.forEach { it.waiting -= change.protagonist }
                loaded()
            }
        }

    private fun edit(
        protagonist: Protagonist,
        current: Map<Protagonist, FollowedRows>,
        change: (MutableMap<SessionId, SessionEntry>) -> Unit,
    ): Map<Protagonist, FollowedRows?> {
        loading[protagonist]?.let {
            change(it)
            return emptyMap()
        }
        val rows = current[protagonist] ?: return emptyMap()
        return mapOf(protagonist to LinkedHashMap(rows).also(change))
    }

    /** The rows of every batch whose follows all caught up, taken out of loading. */
    private fun loaded(): Map<Protagonist, FollowedRows> {
        val done = batches.filter { it.waiting.isEmpty() }
        batches -= done.toSet()
        return done.flatMap { it.members }.associateWith { loading.remove(it).orEmpty() }
    }

    /** The protagonists opened at [revision], and those of them whose follow has not caught up yet. */
    private class Batch(
        val revision: Long,
    ) {
        val members = LinkedHashSet<Protagonist>()
        val waiting = LinkedHashSet<Protagonist>()
    }
}
