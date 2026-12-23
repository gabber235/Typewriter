package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.identity.Session

/**
 * [holding] with [afterNextRead], which runs once, right after the next read of [claims] and before the reader goes on:
 * a claim that changes on another thread between two reads, at a moment the test chooses.
 */
class InterleavedHolding(
    private val holding: Holding,
) : Holding by holding {
    @Volatile
    var afterNextRead: (() -> Unit)? = null

    override val claims: Map<Session, SessionClaim>
        get() = holding.claims.also { afterNextRead?.let { change -> change.also { afterNextRead = null }() } }
}
