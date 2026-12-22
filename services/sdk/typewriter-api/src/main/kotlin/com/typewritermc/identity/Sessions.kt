package com.typewritermc.identity

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.time.Instant
import java.util.UUID

/** One immutable online-session view and its opaque change token. */
data class SessionSnapshot internal constructor(
    val sessions: Map<Session, Instant>,
    val token: String = UUID.randomUUID().toString(),
)

/**
 * The sessions an engine has right now, as its engine kind sees them: Paper's online players, the panel's open tabs.
 * Each engine kind supplies one, and its engine keeps exactly these: a session added is claimed at once, on the thread
 * that added it and before that thread goes on, so a platform event of the join (Paper's `PlayerJoinEvent`) already
 * finds it held; a session removed is left vacant at once, alive for its engine kind's vacancy so another engine or a
 * rejoin takes it over, and only sessions in the set are refreshed. The set may change on any thread, so a game thread
 * updates it without waiting on the network.
 */
interface OnlineSessions {
    /**
     * Hands [changed] every session with the instant it connected: the set as it is now, then the whole set after each
     * change, on the thread that made the change and before it goes on, until the returned handle closes. Each instant is
     * stamped by the engine kind where the connection happens, so of two engines the later connection holds the session
     * however late either engine sees it.
     */
    fun observe(changed: (Map<Session, Instant>) -> Unit): AutoCloseable
}

/**
 * An [OnlineSessions] kept in memory: [connect], [leave] and [replace] change it on any thread and hand the new set to
 * each observer at once, one change at a time in the order they happened.
 */
open class SessionSet(
    initial: Map<Session, Instant> = emptyMap(),
) : OnlineSessions {
    private val current = MutableStateFlow(SessionSnapshot(initial.toMap()))
    private val observers = ArrayList<(Map<Session, Instant>) -> Unit>()

    /** The sessions now, each with the instant it connected. */
    val sessions: Map<Session, Instant> get() = current.value.sessions

    /** Published before synchronous observers run, so their provider reads see this same change. */
    val snapshots: StateFlow<SessionSnapshot> = current.asStateFlow()

    /** [session] connected at [connected]. */
    fun connect(
        session: Session,
        connected: Instant,
    ) = change { it + (session to connected) }

    /** [session] left. */
    fun leave(session: Session) = change { it - session }

    /** The sessions are now exactly [sessions]. */
    fun replace(sessions: Map<Session, Instant>) = change { sessions }

    /** Changes the set by [by]; an unchanged set tells nobody. */
    @Synchronized
    fun change(by: (Map<Session, Instant>) -> Map<Session, Instant>) {
        val next = by(sessions).toMap()
        if (next == sessions) return
        current.value = SessionSnapshot(next)
        observers.toList().forEach { it(next) }
    }

    @Synchronized
    override fun observe(changed: (Map<Session, Instant>) -> Unit): AutoCloseable {
        observers += changed
        changed(sessions)
        return AutoCloseable { synchronized(this) { observers -= changed } }
    }
}
