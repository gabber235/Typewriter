package com.typewritermc.engine.session

import com.typewritermc.engine.events.Holding
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.services.libs.communicator.kv.LeaseChange
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import java.time.Clock
import java.time.Instant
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
 * goes on, so the session is in [claims] at once, and the writes run on the dispatcher of the [leases]' own scope, per
 * session in the order the set changed. Every write runs as work for the session's protagonist, so a drain waits for a
 * write still in flight and names that player when one stalls.
 *
 * It is the engine's [Holding]: its claims are the lease's holder half, and [follow] its reader half.
 */
class SessionKeeper(
    override val engine: Engine,
    private val leases: Leases<EngineId, SessionValue>,
    online: OnlineSessions,
    private val clock: Clock = Clock.systemUTC(),
) : Holding,
    AutoCloseable {
    @Volatile
    private var kept = emptyMap<Session, Instant>()

    /** The sessions in the set by their key, so a claimed key names its session. */
    @Volatile
    private var byKey = emptyMap<String, Session>()

    // Each change of the set is kept on the thread that made it, so a session is claimed before that thread goes on.
    private val observing: AutoCloseable = online.observe(::keep)

    /** The sessions this engine claims now, from the lease's holder half. */
    override val claims: Map<Session, SessionClaim>
        get() {
            val sessions = byKey
            return leases.claims.value.entries
                .mapNotNull { (key, claim) -> sessions[key]?.let { it to claim } }
                .toMap(linkedMapOf())
        }

    override fun observeClaims(changed: () -> Unit): AutoCloseable = leases.observeClaims(changed)

    /**
     * The lease's reader half over the sessions of [protagonists], each followed under its key prefix: a followed newer
     * claim of another engine makes this engine's claim lose at once.
     */
    override fun follow(protagonists: StateFlow<Set<Protagonist>>): Flow<PresenceChange> =
        leases.follow(protagonists.map { wanted -> wanted.mapTo(linkedSetOf(), ::protagonistKeys) }).map { change ->
            when (change) {
                is LeaseChange.Put -> PresenceChange.Put(sessionOf(change.key, change.entry), change.entry)
                is LeaseChange.Expired -> PresenceChange.Ended(sessionOf(change.key, change.last), change.last)
                is LeaseChange.Opened -> PresenceChange.Opened(protagonistOfKeys(change.filter))
                is LeaseChange.Closed -> PresenceChange.Closed(protagonistOfKeys(change.filter))
                is LeaseChange.Caught -> PresenceChange.Caught(protagonistOfKeys(change.filter))
            }
        }

    private fun keep(current: Map<Session, Instant>) {
        val before = kept
        // The keys name the new set before any claim or release, so each change of the claims reads it.
        kept = current
        byKey = current.keys.associateBy { it.key }
        (before.keys - current.keys).forEach { leases.release(it.key, it.protagonist.work) }
        current.forEach { (session, connected) ->
            if (before[session] != connected) {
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
    }

    /** Stops every write and leaves the keys as they are; the keeper's [leases] close with it. */
    override fun close() {
        observing.close()
        leases.close()
    }
}

private val Session.key: String get() = sessionKey(protagonist, id)

/** The session [key] names, of the protagonist its [entry] names. */
private fun sessionOf(
    key: String,
    entry: SessionEntry,
): Session = Session(entry.value.protagonist, SessionId(key.substringAfterLast('.')))

/** Work for [this] protagonist, whose stall or failure is reported to it. */
private val Protagonist.work: WorkSubjects get() = WorkSubjects(setOf(WorkSubject(principal.kind, principal.id)))
