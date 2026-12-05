package com.typewritermc.engine.events

import com.typewritermc.engine.session.Online
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.session.names
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.events.Event
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.SessionArrived
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.services.libs.communicator.kv.LeasePrevious

/**
 * The core session events of one engine, from the two halves of the sessions bucket in its [graph].
 *
 * [SessionArrived] comes from the holder half, at the claim: a session claimed, claimed again with a new connection, or
 * whose key expired under the claim and was written back, which begins a new session. [ProtagonistJoined] follows it
 * once the claim's first write landed finding no entry under the key, when the followed sessions of its protagonist hold
 * no other session. [ProtagonistLeft] fires once a protagonist this engine no longer claims is offline and the last
 * entry this engine saw of it named this engine. A key that expired under a live claim never makes its protagonist
 * leave, since it never left this engine.
 *
 * The reader half is followed only where a handler could run: each protagonist this engine claims while some handler
 * takes [ProtagonistLeft], and each that left until its leave is decided; each whose join waits for its follow while some
 * handler takes [ProtagonistJoined]. Each event is handed to [fire].
 */
internal class SessionEvents(
    private val graph: EngineGraph,
    private val joins: Boolean,
    private val leaves: Boolean,
    private val fire: (Event) -> Unit,
) : AutoCloseable {
    private val joining = LinkedHashSet<Session>()
    private val leaving = LinkedHashSet<Protagonist>()
    private val named = HashSet<Protagonist>()
    private val watches = HashMap<Protagonist, AutoCloseable>()
    private val engine get() = graph.state.engine.id

    /** The claims went from [before] to [after]; the graph holds [after] already. */
    @Synchronized
    fun claimed(
        before: Map<Session, SessionClaim>,
        after: Map<Session, SessionClaim>,
    ) {
        after.forEach { (session, claim) ->
            val was = before[session]
            val renewed = was == null || was.claimed != claim.claimed
            val beganAgain = claim.landed == LeasePrevious.Expired && was?.landed != LeasePrevious.Expired
            if (renewed || beganAgain) fire(SessionArrived(session))
            if (joins && claim.landed == LeasePrevious.None && (renewed || was.landed == null)) joining += session
        }
        joining.retainAll(after.keys)
        val claimed = after.keys.mapTo(hashSetOf()) { it.protagonist }
        if (leaves) leaving += before.keys.map { it.protagonist }.filter { it !in claimed }
        leaving -= claimed
        named -= claimed
        settle()
    }

    /** The followed sessions changed. */
    @Synchronized
    fun followed() = settle()

    private fun settle() {
        joining.toList().forEach { session ->
            val rows = loaded(session.protagonist) ?: return@forEach
            joining -= session
            if (rows.keys.none { it != session.id }) fire(ProtagonistJoined(session.protagonist))
        }
        leaving.toList().forEach { protagonist ->
            val rows = loaded(protagonist) ?: return@forEach
            when {
                !graph.read(Online(protagonist)) && protagonist in named -> {
                    leaving -= protagonist
                    named -= protagonist
                    fire(ProtagonistLeft(protagonist))
                }

                rows.values.any { it.names(engine) } -> {
                    named += protagonist
                }

                // Another engine holds it last, or its sessions ended before this engine saw them: not this engine's leave.
                else -> {
                    leaving -= protagonist
                    named -= protagonist
                }
            }
        }
        watch()
    }

    /**
     * The followed sessions of [protagonist] in the graph's state, or null while its follow has not caught up. Read from
     * the state, not through the graph: this part reacts to each change rather than deriving a value.
     */
    private fun loaded(protagonist: Protagonist) = graph.state.followed[protagonist]

    /** Keeps exactly the protagonists a handler could need followed demanded. */
    private fun watch() {
        val wanted = LinkedHashSet<Protagonist>()
        joining.mapTo(wanted) { it.protagonist }
        if (leaves) {
            graph.state.held.mapTo(wanted) { it.protagonist }
            wanted += leaving
        }
        (watches.keys - wanted).forEach { watches.remove(it)?.close() }
        (wanted - watches.keys).forEach { watches[it] = graph.observe(FollowedSessions(it)) }
    }

    @Synchronized
    override fun close() {
        watches.values.forEach(AutoCloseable::close)
        watches.clear()
    }
}
