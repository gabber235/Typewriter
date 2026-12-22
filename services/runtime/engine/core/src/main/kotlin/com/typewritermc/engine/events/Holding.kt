package com.typewritermc.engine.events

import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow

/**
 * The sessions bucket as this engine sees it, with its two halves. The holder half is the sessions this engine claims,
 * the sessions its engine kind has online, known without the broker: from the claim until its release or its loss to a
 * newer claim of another engine. The reader half follows the sessions of the protagonists the engine graph demands,
 * whoever holds them. An occurrence about a subject this engine does not hold runs none of its handlers here, except a
 * core session event and what its chain starts. An emitted event is delivered to the engines that hold the subject; what
 * a source observed is dropped.
 */
interface Holding {
    /** The engine that holds them, which a book's condition is asked by. */
    val engine: Engine

    /** The sessions this engine claims at this moment, each with what its claim's writes found. */
    val claims: Map<Session, SessionClaim>

    /**
     * Calls [changed] after each change of [claims], on the thread that made it and before that thread goes on, so a
     * session claimed at a join is held before any source decides an event of the same platform event; [changed] reads
     * [claims] itself, as a call may come for a change another call already saw. Until the returned handle closes.
     */
    fun observeClaims(changed: () -> Unit): AutoCloseable

    /**
     * Follows the sessions of each protagonist [protagonists] names at each moment: a protagonist added reports
     * [PresenceChange.Opened], each of its live sessions and then [PresenceChange.Caught]; one removed reports
     * [PresenceChange.Closed] after everything its follow reported. One removed and added again before the follow saw
     * the removal stays followed.
     */
    fun follow(protagonists: StateFlow<Set<Protagonist>>): Flow<PresenceChange>
}

/** The sessions this engine claims at this moment. */
val Holding.held: Set<Session> get() = claims.keys

/**
 * Whether this engine holds [subject]: a session it claims, a protagonist with a session it claims, or an engine, which
 * every engine runs for.
 */
fun Holding.holds(subject: Identity): Boolean =
    when (subject) {
        is Session -> subject in held
        is Protagonist -> held.any { it.protagonist == subject }
        is Engine -> true
        else -> false
    }
