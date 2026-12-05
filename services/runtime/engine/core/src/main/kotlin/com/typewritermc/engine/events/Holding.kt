package com.typewritermc.engine.events

import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import kotlinx.coroutines.flow.Flow

/**
 * The sessions this engine holds now, known without the broker: the session keeper answers from the lease's holder
 * half, the sessions it claims, from the claim until its release or its loss to a newer claim of another engine. An
 * emitted event about a subject this engine does not hold runs none of its handlers here; it is dropped until cross
 * engine delivery forwards it to the engine that does.
 */
interface Holding {
    /** The engine that holds them, which a book's condition is asked by. */
    val engine: Engine

    /** The sessions held at this moment. */
    val held: Set<Session>

    /** [held] now and after each change. */
    val heldChanges: Flow<Set<Session>>
}

/**
 * Whether this engine holds [subject]: a session it claims, a protagonist with a session it claims, or an engine, which
 * every engine runs for.
 */
fun Holding.holds(subject: Identity): Boolean =
    when (subject) {
        is Session -> subject in held
        is Protagonist -> held.any { it.protagonist == subject }
        is Engine -> true
    }

/** The subjects this engine holds now: each session it claims and each protagonist of one. */
val Holding.subjects: Set<Identity>
    get() = held.flatMapTo(linkedSetOf()) { listOf(it, it.protagonist) }
