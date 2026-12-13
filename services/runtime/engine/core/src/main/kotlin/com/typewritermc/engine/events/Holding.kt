package com.typewritermc.engine.events

import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session

/**
 * The sessions this engine holds: the sessions its engine kind has online, which its keeper claims. An occurrence
 * about a subject this engine does not hold runs none of its handlers here; it is dropped until cross engine delivery
 * forwards it to the engine that does.
 */
interface Holding {
    /** The engine that holds them. */
    val engine: Engine

    /** The sessions this engine holds at this moment. */
    val held: Set<Session>

    /**
     * Calls [changed] after each change of [held], on the thread that made it and before that thread goes on, so a
     * session held at a join is held before any source decides an event of the same platform event; [changed] reads
     * [held] itself, as a call may come for a change another call already saw. Until the returned handle closes.
     */
    fun observeHeld(changed: () -> Unit): AutoCloseable
}

/**
 * Whether this engine holds [subject]: a session it holds, a protagonist with a session it holds, or an engine, which
 * every engine runs for.
 */
fun Holding.holds(subject: Identity): Boolean =
    when (subject) {
        is Session -> subject in held
        is Protagonist -> held.any { it.protagonist == subject }
        is Engine -> true
    }
