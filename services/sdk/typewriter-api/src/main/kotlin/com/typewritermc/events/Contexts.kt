package com.typewritermc.events

import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import kotlin.time.Instant

/**
 * What a formula along a chain reads besides what the chain brings along: the engine it runs on. A chain has a protagonist
 * only when an entry gave one or a link filled one in, so that is read as every other value of the chain.
 */
interface InteractionContext {
    val engine: Engine
}

/** What a formula reads that is always asked about one player, whatever a chain brings along. */
interface PlayerContext : InteractionContext {
    val protagonist: Protagonist
}

/** What a formula of an entry about one event reads: that event, whose fields it also reads by their own name. */
interface EventContext<E : Event> : InteractionContext {
    val event: E
}

/**
 * What a formula of an entry about one variable reads: the value a write left in it and the one it found, beside the
 * player the variable is kept for. Without a stored value each is the default.
 */
interface VariableContext<T> : PlayerContext {
    val value: T
    val previous: T
}

/**
 * What the changes of an entry about a deadline read: the value whose moment has passed, as it is when they run, beside
 * the player it is kept for.
 */
interface DeadlineContext<T> : PlayerContext {
    val value: T
}

/** What the changes of an entry on a schedule read. It runs once for everyone, so there is no player. */
interface CalendarContext {
    /** The moment of the schedule it runs for, which is before now when it runs late. */
    val scheduled: Instant
}
