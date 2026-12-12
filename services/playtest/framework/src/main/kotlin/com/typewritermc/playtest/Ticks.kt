package com.typewritermc.playtest

/** A number of client ticks, for how long an input holds a key or a button, or waits. */
@JvmInline
value class Ticks(
    val count: Int,
) {
    init {
        require(count > 0) { "an input lasts at least one tick, not $count" }
    }
}

val Int.ticks: Ticks get() = Ticks(this)
