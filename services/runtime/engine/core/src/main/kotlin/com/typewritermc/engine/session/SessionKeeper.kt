package com.typewritermc.engine.session

import com.typewritermc.engine.events.Holding
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.Sessions
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import java.time.Clock
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.seconds

/**
 * How an engine kind keeps its sessions: the [lease] timings of their keys. A session left by a quit stays vacant for
 * the lease's vacancy, the kind's time for a takeover.
 */
data class SessionTimings(
    val lease: LeaseTimings,
) {
    companion object {
        /** A Minecraft player: 20 second refresh, 60 second time to live, 10 second vacancy. */
        val MINECRAFT: SessionTimings = SessionTimings(LeaseTimings(refresh = 20.seconds, ttl = 60.seconds, vacancy = 10.seconds))

        /**
         * A panel tab: 15 second refresh on the lease's own timer, 45 second time to live, 45 second vacancy after it
         * leaves, the presence expiry. A heartbeat only moves the tab's deadline in the panel engine's set.
         */
        val PANEL: SessionTimings = SessionTimings(LeaseTimings(refresh = 15.seconds, ttl = 45.seconds, vacancy = 45.seconds))
    }
}

/**
 * Keeps this engine's sessions on [leases], this engine's leases in the Realm's sessions bucket, exactly the sessions
 * its engine kind has in [online], one lease per session. A session added to the set claims its key with the instant it
 * connected, as its engine kind stamped it, and a new session begins at that instant; one whose key expired while it
 * stayed in the set begins again when it is written back, and an existing entry keeps when it began; a session whose
 * instant changed connected again and claims again; of two engines claiming one session, the later connection holds it,
 * so a server move works in either order of join and quit and a late write of an engine the protagonist left never
 * displaces the engine it moved to. A session removed from the set is left vacant at once: alive for the vacancy so
 * another engine or a rejoin takes it over, but held by nobody, and this engine never refreshes it again. Closing stops
 * every write and leaves the keys, so a reloaded engine takes over the sessions it starts with and a crashed one lets
 * them expire.
 *
 * The set may change on any thread; the keeper claims and releases on the thread that changed it, before that thread
 * goes on, so the session is [held] at once, and the writes run on the dispatcher of the [leases]' own scope, per
 * session in the order the set changed. Every write runs as work for the session's protagonist, so a drain waits for a
 * write still in flight and names that player when one stalls.
 */
class SessionKeeper(
    override val engine: Engine,
    private val leases: Leases<EngineId, SessionValue>,
    online: OnlineSessions,
    private val clock: Clock = Clock.systemUTC(),
) : Sessions,
    Holding,
    AutoCloseable {
    @Volatile
    private var kept = emptyMap<Session, Instant>()
    private val observers = CopyOnWriteArrayList<() -> Unit>()

    // Each change of the set is kept on the thread that made it, so a session is held before that thread goes on.
    private val observing: AutoCloseable = online.observe(::keep)

    override val held: Set<Session> get() = kept.keys

    override fun observeHeld(changed: () -> Unit): AutoCloseable {
        observers += changed
        return AutoCloseable { observers -= changed }
    }

    private fun keep(current: Map<Session, Instant>) {
        (kept.keys - current.keys).forEach { leases.release(it.key, it.protagonist.work) }
        current.forEach { (session, connected) ->
            if (kept[session] != connected) {
                leases.claim(session.key, connected, session.protagonist.work) { previous ->
                    val since =
                        when (previous) {
                            is LeasePrevious.Kept -> previous.value.since

                            // The key's expiry ended the session it kept, so the session begins again now.
                            LeasePrevious.Expired -> clock.instant()

                            LeasePrevious.None -> connected
                        }
                    SessionValue(session.protagonist, since)
                }
            }
        }
        kept = current
        observers.forEach { it() }
    }

    override suspend fun holders(protagonist: Protagonist): Set<EngineId> =
        leases.entries(protagonistKeys(protagonist)).mapNotNullTo(linkedSetOf()) { it.holder }

    /** Stops every write and leaves the keys as they are; the keeper's [leases] close with it. */
    override fun close() {
        observing.close()
        leases.close()
    }
}

private val Session.key: String get() = sessionKey(protagonist, id)

/** Work for [this] protagonist, whose stall or failure is reported to it. */
private val Protagonist.work: WorkSubjects get() = WorkSubjects(setOf(WorkSubject(principal.kind, principal.id)))
