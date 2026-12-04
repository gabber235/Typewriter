package com.typewritermc.engine.events

import com.typewritermc.identity.Identity

/**
 * Whether this engine holds a subject now, known without the broker: the session keeper answers from the lease's
 * holder half, the sessions it claims. An emitted event about a subject this engine does not hold runs none of its
 * handlers here; it is dropped until cross engine delivery forwards it to the engine that does.
 */
fun interface Holding {
    fun holds(subject: Identity): Boolean
}
