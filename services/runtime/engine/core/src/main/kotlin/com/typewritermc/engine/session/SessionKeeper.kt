package com.typewritermc.engine.session

import com.typewritermc.engine.events.Holding
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.identity.Sessions
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.services.libs.communicator.kv.LeaseChange
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.services.libs.communicator.kv.Wanted
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import java.time.Clock
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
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
 * its engine kind has in [online], one lease per session. A session added to the set claims its key with the instant it connected, as its engine kind
 * stamped it, however late this keeper sees it, and a new session begins at that instant; one whose key expired while
 * it stayed in the set begins again when it is written back, and an existing entry keeps when it began; a session whose instant changed connected again and claims again; of two engines
 * claiming one session, the later connection holds it, so a server move works in either order of join and quit and a
 * late write of an engine the protagonist left never displaces the engine it moved to. A session removed from the set
 * is left vacant at once: alive for the vacancy so another engine or a rejoin takes it over, but held by nobody, and
 * this engine never refreshes it again. Closing stops every write and leaves the keys, so a reloaded engine takes over
 * the sessions it starts with and a crashed one lets them expire.
 *
 * The set may change on any thread; the keeper follows it on [parent], and the writes run on the dispatcher of the
 * [leases]' own scope, per session in the order the set changed.
 * A session added and removed again before the keeper saw the set is never written. Every write runs as work for the
 * session's protagonist, so a write still in flight holds that player's ticks in a stepped game test and a failed one
 * is reported to it.
 */
class SessionKeeper(
    override val engine: Engine,
    private val leases: Leases<EngineId, SessionValue>,
    online: OnlineSessions,
    parent: CoroutineScope,
    private val clock: Clock = Clock.systemUTC(),
) : Sessions,
    Holding,
    AutoCloseable {
    /** Every session the keeper was asked to keep, by its key, so a claimed key names its session. */
    private val known = ConcurrentHashMap<String, Session>()

    private val keeping: Job =
        parent.launch(start = CoroutineStart.UNDISPATCHED) {
            leases.keep(
                online.sessions.map { current ->
                    current.entries.associate { (session, connected) ->
                        known[session.key] = session
                        session.key to session.wanted(connected)
                    }
                },
            )
        }

    /** The sessions this engine claims now, from the lease's holder half, as [Holding] reads them. */
    override val claims: Map<Session, SessionClaim> get() = sessionsOf(leases.claims.value)

    override val claimChanges: Flow<Map<Session, SessionClaim>> = leases.claims.map(::sessionsOf).distinctUntilChanged()

    private fun sessionsOf(claims: Map<String, SessionClaim>): Map<Session, SessionClaim> =
        claims.entries.mapNotNull { (key, claim) -> known[key]?.let { it to claim } }.toMap(linkedMapOf())

    /**
     * The lease's reader half over the sessions of [protagonists], each followed under its key prefix: a followed newer
     * claim of another engine makes this engine's claim lose at once.
     */
    override fun follow(protagonists: StateFlow<Set<Protagonist>>): Flow<PresenceChange> {
        val byFilter = ConcurrentHashMap<String, Protagonist>()
        val filters =
            protagonists.map { wanted ->
                wanted.associateByTo(byFilter, ::protagonistKeys)
                wanted.mapTo(linkedSetOf(), ::protagonistKeys)
            }
        return leases.follow(filters).mapNotNull { change ->
            when (change) {
                is LeaseChange.Put -> PresenceChange.Put(sessionOf(change.key, change.entry), change.entry)
                is LeaseChange.Expired -> PresenceChange.Ended(sessionOf(change.key, change.last), change.last)
                is LeaseChange.Caught -> byFilter[change.filter]?.let(PresenceChange::Caught)
            }
        }
    }

    /**
     * The lease [this] session wants as of [connected], written as work for its protagonist: a new session begins at
     * [connected], an existing entry keeps when it began, and a key that expired under the claim begins again now.
     */
    private fun Session.wanted(connected: Instant): Wanted<SessionValue> =
        Wanted(connected, protagonist.work) { previous ->
            val since =
                when (previous) {
                    is LeasePrevious.Kept -> previous.value.since

                    // The key's expiry ended the session it kept, so the session begins again now.
                    LeasePrevious.Expired -> clock.instant()

                    LeasePrevious.None -> connected
                }
            SessionValue(protagonist, since)
        }

    override suspend fun holders(protagonist: Protagonist): Set<EngineId> =
        leases.entries(protagonistKeys(protagonist)).mapNotNullTo(linkedSetOf()) { it.holder }

    /** Stops every write and leaves the keys as they are; the keeper's [leases] close with it. */
    override fun close() {
        keeping.cancel()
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
