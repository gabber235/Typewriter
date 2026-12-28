package com.typewritermc.engine.events

import com.typewritermc.engine.evidence.Causes
import com.typewritermc.events.Origin
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Session

/** What a chain hands on to every event it emits, sends or fires. */
internal data class Lineage(
    /** The subject of a chain that runs on this engine whatever it holds: what it starts for that subject does too. */
    val here: Identity? = null,
    /** Who caused the occurrence the chain runs for. A start fired into an entry has no cause of its own. */
    val origin: Origin? = null,
    /** The publication the chain was asked to run with, and so is all it starts. */
    val publication: String? = null,
    /**
     * The subject whose every holder runs this same chain: each runs what it emits about that subject itself, so
     * sending it on would run it once per holder everywhere.
     */
    val everywhere: Identity? = null,
    /**
     * The connections the chain runs for, by claim id, none for a chain about no connection. Once one of them is gone,
     * nothing the chain starts about that session or its protagonist runs any more, on any engine.
     */
    val claims: Map<Session, String> = emptyMap(),
    /** The occurrences whose chain this is, which what it starts names as its causes. */
    val causes: Causes = Causes.NONE,
    /**
     * Who caused the event the chain began with, null when nobody did. Equal starts in one tick are one only when the same
     * player caused them, as an autoclicker does. Its later steps have no origin of their own and keep this.
     */
    val causedBy: PrincipalId? = origin?.principal,
) {
    /** What a chain about [subject] for [claims] keeps: what holds for one subject says nothing about another. */
    fun about(
        subject: Identity?,
        claims: Map<Session, String>,
    ): Lineage = copy(here = here.takeIf { it == subject }, everywhere = everywhere.takeIf { it == subject }, claims = claims)

    /** The connections of [subject] the chain runs for. */
    fun claimsOf(subject: Identity): Map<Session, String> = claims.filterKeys { it.isOf(subject) }

    companion object {
        /** A chain that a source or the engine itself starts. */
        val NONE = Lineage()
    }
}
