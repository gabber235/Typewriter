package com.typewritermc.engine.session

import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.HeldClaims
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.NotLoaded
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
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update

/**
 * A session this engine claims: the instant it connected, and what the write that began the key's current life found
 * under it, null until that write landed.
 */
typealias SessionClaim = LeaseClaim<SessionValue>

/** The live sessions of one protagonist as the reader half reports them, held or vacant, by session id. */
typealias FollowedRows = Map<SessionId, SessionEntry>

/**
 * One change the reader half of the sessions bucket reports about a followed protagonist. A follow of a protagonist
 * reports [Opened], its sessions, [Caught], then later changes, and [Closed] once it ends; what it reports belongs to
 * the follow opened last, never to an earlier one.
 */
sealed interface PresenceChange {
    /** A follow of [protagonist] began; its sessions follow until [Caught]. */
    data class Opened(
        val protagonist: Protagonist,
    ) : PresenceChange

    /** The follow of [protagonist] ended; nothing more is reported about it until it opens again. */
    data class Closed(
        val protagonist: Protagonist,
    ) : PresenceChange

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
 * session, known without the broker; another engine counts from the followed sessions, so until the protagonist's
 * follow caught up the read has no answer ([NotLoaded]). Reading it is what makes the engine follow the protagonist.
 */
data class HoldersOf(
    val subject: Identity,
) : Query<EngineState, Set<EngineId>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<EngineId> {
        if (subject is Engine) return setOf(subject.id)
        val holds = reads.read(HoldsOf(subject))
        val elsewhere = holds.elsewhere.values.mapTo(linkedSetOf()) { it.holder }
        return if (holds.here.isEmpty()) elsewhere else elsewhere + reads.read(ThisEngine).id
    }
}

/**
 * The live holds on the sessions of one subject at one revision: [here] the id of this engine's claim on each session
 * it holds, [elsewhere] the hold of every session another engine has.
 */
data class Holds(
    val here: Map<Session, String>,
    val elsewhere: Map<Session, LeaseState.Held<EngineId>>,
)

/**
 * The [Holds] on [subject]: itself for a session, every session of it for a protagonist, none for any other subject. It
 * has no answer until the protagonist's follow caught up ([NotLoaded]).
 */
data class HoldsOf(
    val subject: Identity,
) : Query<EngineState, Holds> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Holds {
        val protagonist =
            when (subject) {
                is Session -> subject.protagonist
                is Protagonist -> subject
                else -> return Holds(emptyMap(), emptyMap())
            }
        val engine = reads.read(ThisEngine).id
        val about = { session: Session -> session == subject || session.protagonist == subject }
        // This engine counts only while it claims the subject: a followed row naming it may be older than its release.
        val here = reads.read(HeldClaims).filterKeys(about)
        val elsewhere = LinkedHashMap<Session, LeaseState.Held<EngineId>>()
        reads.read(FollowedSessions(protagonist)).forEach { (id, entry) ->
            val session = Session(protagonist, id)
            val held = entry.state as? LeaseState.Held ?: return@forEach
            if (about(session) && held.holder != engine && session !in here) elsewhere[session] = held
        }
        return Holds(here, elsewhere)
    }
}

/**
 * Whether [subject] is online: a session while its key lives, held or vacant; a protagonist while it has one; an engine
 * always. A subject this engine claims is online without the broker; any other is read from the followed sessions, so
 * until its protagonist's follow caught up the read has no answer ([NotLoaded]).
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
            else -> subject in reads.read(HeldSubjects)
        }
}

/** Whether this entry names [engine]: as its holder, or as the one that left a vacant key. */
internal fun SessionEntry.names(engine: EngineId): Boolean =
    when (val state = state) {
        is LeaseState.Held -> state.holder == engine
        is LeaseState.Vacant -> state.last == engine
    }

/**
 * What the reader half follows, as the engine graph's demand drives it: [followed] names the protagonists whose
 * sessions the graph demands, and the reader half follows them in order. A protagonist's sessions load from the
 * follow's [PresenceChange.Opened] until it caught up, and are then set at once; later changes edit the rows set. Its
 * [PresenceChange.Closed] takes the rows away, so a later follow has no answer until it catches up again. A demand that
 * closes and opens again before the reader half saw it close keeps its follow, and so its rows.
 */
internal class PresenceFollow {
    val followed = MutableStateFlow<Set<Protagonist>>(emptySet())
    private val loading = HashMap<Protagonist, MutableMap<SessionId, SessionEntry>>()

    /** The graph demands [protagonists] now as well. */
    fun open(protagonists: Set<Protagonist>) {
        if (protagonists.isNotEmpty()) followed.update { it + protagonists }
    }

    /** The graph no longer demands [protagonists]. */
    fun close(protagonists: Set<Protagonist>) {
        if (protagonists.isNotEmpty()) followed.update { it - protagonists }
    }

    /** What [change] sets, given the rows [current] holds: a protagonist's rows, or null once it has no answer. */
    @Synchronized
    fun apply(
        change: PresenceChange,
        current: Map<Protagonist, FollowedRows>,
    ): Map<Protagonist, FollowedRows?> =
        when (change) {
            is PresenceChange.Opened -> {
                forget(change.protagonist, current).also { loading[change.protagonist] = LinkedHashMap() }
            }

            is PresenceChange.Closed -> {
                forget(change.protagonist, current)
            }

            is PresenceChange.Put -> {
                edit(change.session.protagonist, current) { it[change.session.id] = change.entry }
            }

            is PresenceChange.Ended -> {
                edit(change.session.protagonist, current) { it.remove(change.session.id) }
            }

            is PresenceChange.Caught -> {
                loading.remove(change.protagonist)?.let { mapOf(change.protagonist to it) }.orEmpty()
            }
        }

    /** Drops what [protagonist]'s earlier follow loaded or set, so it has no answer. */
    private fun forget(
        protagonist: Protagonist,
        current: Map<Protagonist, FollowedRows>,
    ): Map<Protagonist, FollowedRows?> {
        loading.remove(protagonist)
        return if (protagonist in current) mapOf(protagonist to null) else emptyMap()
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
}
