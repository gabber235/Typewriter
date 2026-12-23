package com.typewritermc.engine.events

import com.typewritermc.events.Origin
import com.typewritermc.identity.Identity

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
) {
    /** What a chain about [subject] keeps: what holds for one subject says nothing about another. */
    fun about(subject: Identity?): Lineage = copy(here = here.takeIf { it == subject }, everywhere = everywhere.takeIf { it == subject })

    companion object {
        /** A chain that a source or the engine itself starts. */
        val NONE = Lineage()
    }
}
