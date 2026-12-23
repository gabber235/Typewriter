package com.typewritermc.engine.events

import com.typewritermc.engine.session.FollowedRows
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.session.names
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.GraphReader
import com.typewritermc.events.Event
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.SessionArrived
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import java.time.Instant
import kotlin.reflect.KClass

/**
 * The core session events of one engine, from the two halves of the sessions bucket in its [graph].
 *
 * [SessionArrived] comes from the holder half, at the claim: a session claimed, claimed again with a new connection, or
 * whose key expired under the claim and was written back, which begins a new session. [ProtagonistJoined] follows it
 * once the claim's first write landed finding no entry under the key and the protagonist's followed sessions hold none
 * that began before it, so of two first sessions that begin at once on two engines the earlier one joins.
 * [ProtagonistLeft] fires once a protagonist this engine no longer claims is offline and the last entry this engine saw
 * of it named this engine. A key that expired under a live claim never makes its protagonist leave, since it never left
 * this engine.
 *
 * The reader half is followed only where a handler of [plans] could run ([CouldRun]): each protagonist this engine
 * claims while one could run for its [ProtagonistLeft], and each that left until its leave is decided; each whose join
 * waits for its sessions while one could run for its [ProtagonistJoined]. What could run changes with each publication
 * and book condition, so the runtime [settle]s after every change of the graph. Each event is handed to [fire].
 *
 * A live writer follows who may leave only while something reads what it writes ([wants]). For a join it always counts:
 * nobody reads a value of someone who is not here yet, and the sessions are followed only until the join is decided.
 */
internal class SessionEvents(
    private val graph: EngineGraph,
    plans: List<HandlerPlan<*>>,
    private val bindings: EventBindings,
    private val shapes: Map<KClass<out Event>, EventShape<*>>,
    private val wants: (HandlerPlan<*>) -> Boolean,
    private val fire: (Event) -> Unit,
) : AutoCloseable {
    private val joinPlans = plans.filter { it.event.java.isAssignableFrom(ProtagonistJoined::class.java) }
    private val leavePlans = plans.filter { it.event.java.isAssignableFrom(ProtagonistLeft::class.java) }

    /** Sessions whose first write found no entry, by the instant they began, until their protagonist's sessions load. */
    private val joining = LinkedHashMap<Session, Instant>()

    /** Joins and leaves not asked yet whether a handler could run for them, a leave with the handlers it concerns. */
    private val newJoins = LinkedHashMap<Session, Instant>()
    private val newLeaves = LinkedHashMap<Protagonist, List<HandlerPlan<*>>>()

    /** How many settles began, and the latest of them that was applied. */
    private var begun = 0L
    private var applied = 0L
    private val leaving = LinkedHashSet<Protagonist>()
    private val named = HashSet<Protagonist>()
    private val watches = HashMap<Protagonist, AutoCloseable>()
    private val engine get() = graph.state.engine.id

    /** The claims went from [before] to [after]; the graph holds [after] already. The runtime [settle]s next. */
    @Synchronized
    fun claimed(
        before: Map<Session, SessionClaim>,
        after: Map<Session, SessionClaim>,
    ) {
        after.forEach { (session, claim) ->
            val was = before[session]
            val renewed = was == null || was.claimed != claim.claimed
            val beganAgain = claim.landed == LeasePrevious.Expired && claim.lives > (was?.lives ?: 0)
            if (renewed || beganAgain) fire(SessionArrived(session))
            // A new session begins at the instant its claim carries.
            if (claim.landed == LeasePrevious.None && (renewed || was.landed == null)) newJoins[session] = claim.claimed
        }
        joining.keys.retainAll(after.keys)
        newJoins.keys.retainAll(after.keys)
        val claimed = after.keys.mapTo(hashSetOf()) { it.protagonist }
        val leavers = leavePlans.filter(wants)
        before.keys
            .map { it.protagonist }
            .filter { it !in claimed }
            .forEach { newLeaves[it] = leavers }
        newLeaves -= claimed
        leaving -= claimed
        named -= claimed
    }

    /**
     * Decides each join and leave whose sessions loaded, and follows exactly what the rest still needs. Whether a
     * handler could run may take a book's formula, so [reads] is asked before this part is locked: a slow one must not
     * hold up the thread that claims a session.
     */
    fun settle(reads: GraphReader) {
        val asked =
            synchronized(this) {
                Asked(++begun, newJoins.toMap(), newLeaves.toMap(), leavePlans.filter(wants), graph.state.held.map { it.protagonist })
            }
        val joins = asked.joins.filterKeys { reads.could(joinPlans, ProtagonistJoined::class, it.protagonist) }
        val leaves = asked.leaves.filter { (protagonist, plans) -> reads.could(plans, ProtagonistLeft::class, protagonist) }
        val watched = asked.held.filter { reads.could(asked.leavers, ProtagonistLeft::class, it) }
        synchronized(this) {
            asked.joins.forEach { (session, began) -> if (newJoins.remove(session, began) && session in joins) joining[session] = began }
            asked.leaves.forEach { (protagonist, plans) ->
                if (newLeaves.remove(protagonist, plans) && protagonist in leaves) leaving += protagonist
            }
            decide()
            if (asked.number > applied) {
                applied = asked.number
                watch(watched)
            }
        }
    }

    /** What one settle asks the graph about. */
    private class Asked(
        val number: Long,
        val joins: Map<Session, Instant>,
        val leaves: Map<Protagonist, List<HandlerPlan<*>>>,
        val leavers: List<HandlerPlan<*>>,
        val held: List<Protagonist>,
    )

    private fun decide() {
        joining.entries.toList().forEach { (session, began) ->
            val rows = loaded(session.protagonist) ?: return@forEach
            joining -= session
            if (rows.none { (id, entry) -> id != session.id && entry.value.since.beganBefore(id.value, began, session.id.value) }) {
                fire(ProtagonistJoined(session.protagonist))
            }
        }
        leaving.toList().forEach { protagonist ->
            val rows = loaded(protagonist) ?: return@forEach
            when {
                rows.isEmpty() && protagonist in named -> {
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
    }

    /**
     * The followed sessions of [protagonist] in the graph's state, or null while its follow has not caught up. Read from
     * the state, not through the graph: this part reacts to each change rather than deriving a value.
     */
    private fun loaded(protagonist: Protagonist): FollowedRows? = graph.state.followed[protagonist]

    /** Whether a handler of [plans] could run for [event] about [protagonist] now. */
    private fun GraphReader.could(
        plans: List<HandlerPlan<*>>,
        event: KClass<out Event>,
        protagonist: Protagonist,
    ): Boolean = plans.isNotEmpty() && read(CouldRun(plans, event, protagonist, shapes[event], bindings))

    /** Keeps exactly the protagonists a handler could need followed demanded: those of [watched], and who is not decided yet. */
    private fun watch(watched: List<Protagonist>) {
        val wanted = LinkedHashSet(watched)
        joining.keys.mapTo(wanted) { it.protagonist }
        wanted += leaving
        (watches.keys - wanted).forEach { watches.remove(it)?.close() }
        (wanted - watches.keys).forEach { watches[it] = graph.observe(FollowedSessions(it)) }
    }

    @Synchronized
    override fun close() {
        watches.values.forEach(AutoCloseable::close)
        watches.clear()
    }
}

/** Whether a session with id [id] that began at [this] began before the session [own] that began at [began]. */
private fun Instant.beganBefore(
    id: String,
    began: Instant,
    own: String,
): Boolean = this < began || (this == began && id < own)
