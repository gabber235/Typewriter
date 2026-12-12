package com.typewritermc.engine.events

import com.typewritermc.events.EventKey
import kotlinx.coroutines.flow.StateFlow
import kotlin.time.Duration

/**
 * The event sources this engine has open, for whatever must know whether one is: the game verification framework waits
 * until no source of an event is open before content it writes opens one afresh. A source opens with its first key and
 * closes once a key no longer demanded stayed so for the demand grace and the next expiry pass ran.
 */
interface OpenSources {
    /** Every source open now, in the order they opened, each with the keys it serves; it changes as sources open and close. */
    val open: StateFlow<List<OpenSource>>

    /**
     * How long after its last key stopped being demanded a source is closed at the latest: the demand grace, then up to
     * one expiry period, which is the grace again.
     */
    val closeWithin: Duration
}

/** An open source: its class [source], the event class it produces, [event], and the keys it serves. */
data class OpenSource(
    val source: String,
    val event: String,
    val keys: List<EventKey<*>>,
)
