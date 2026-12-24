package com.typewritermc.events

/**
 * One happening of an event. The engine gives an event its id where it starts, at the [Sink] of its source or where a
 * handler emits it, and never while it looks for who wants it. The id stays in the [Context] of all that follows, so
 * what the event decides by chance comes out the same for every rule that asks, and anew for the next event.
 */
@JvmInline
value class OccurrenceId(
    val value: String,
)
