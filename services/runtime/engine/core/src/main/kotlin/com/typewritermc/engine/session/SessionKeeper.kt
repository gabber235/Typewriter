package com.typewritermc.engine.session

import com.typewritermc.engine.events.Holding
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.Sessions
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.services.libs.communicator.kv.Wanted
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.map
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

    /**
     * The sessions this engine claims now, from the lease's holder half, known without the broker: a session is held
     * from its claim until its release or its loss to a newer claim of another engine.
     */
    val held: Set<Session> get() = leases.claims.value.keys.mapNotNullTo(linkedSetOf()) { known[it] }

    /**
     * Whether this engine holds [subject]: a session it claims, a protagonist with a session it claims, or this engine
     * itself, which every engine holds.
     */
    override fun holds(subject: Identity): Boolean =
        when (subject) {
            is Session -> subject.key in leases.claims.value
            is Protagonist -> held.any { it.protagonist == subject }
            is Engine -> true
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

/** Work for [this] protagonist, whose stall or failure is reported to it. */
private val Protagonist.work: WorkSubjects get() = WorkSubjects(setOf(WorkSubject(principal.kind, principal.id)))
