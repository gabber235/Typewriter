package com.typewritermc.engine.minecraft.item

import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

// What the game refuses in a component, each with a reason a creator can act on. The generated components use these too.

internal fun Int.requireWhole(
    what: String,
    least: Int = Int.MIN_VALUE,
    most: Int = Int.MAX_VALUE,
) {
    require(this >= least) { "The $what must be at least $least, not $this." }
    require(this <= most) { "The $what must be at most $most, not $this." }
}

internal fun Float.requireDecimal(
    what: String,
    least: Float = -Float.MAX_VALUE,
    most: Float = Float.MAX_VALUE,
    above: Float? = null,
) {
    require(isFinite()) { "The $what must be finite." }
    require(this >= least) { "The $what must be at least $least, not $this." }
    require(this <= most) { "The $what must be at most $most, not $this." }
    require(above == null || this > above) { "The $what must be more than $above, not $this." }
}

internal fun Double.requireFinite(what: String) = require(isFinite()) { "The $what must be finite." }

internal fun String.requireLength(
    what: String,
    most: Int,
) = require(length <= most) { "The $what can be at most $most characters long, not $length." }

internal fun Collection<*>.requireSize(
    what: String,
    least: Int = 0,
    most: Int = Int.MAX_VALUE,
) = require(size in least..most) {
    if (least == most) "There must be $least $what, not $size." else "There can be $least to $most $what, not $size."
}

/** The game counts these in seconds, and an authored time in whole milliseconds. */
internal fun Duration.requireSeconds(
    what: String,
    isAbove: Boolean,
) {
    require(isFinite() && inWholeMilliseconds.milliseconds == this) { "The $what must be a number of whole milliseconds, not $this." }
    require(if (isAbove) isPositive() else !isNegative()) { "The $what must ${if (isAbove) "take some time" else "not be below zero"}." }
}

/** The game counts these in ticks, so a time between two ticks would come back changed. */
internal fun Duration.requireTicks(
    what: String,
    least: Int = 0,
) {
    val ticks = inWholeMilliseconds / TICK_MILLISECONDS
    val isWhole = isFinite() && (ticks * TICK_MILLISECONDS).milliseconds == this
    require(isWhole) { "The $what must be a number of whole ticks of $TICK_MILLISECONDS milliseconds, not $this." }
    require(ticks in least..Int.MAX_VALUE) { "The $what must be at least $least ticks, not $ticks." }
}

const val TICK_MILLISECONDS = 50L

/** Refuses more data than one item can carry through a message. */
internal fun Nbt.Compound.requireKeepable() {
    var depth = 0
    var size = 0L
    levels().forEach { level ->
        depth++
        size += level.sumOf { it.weight().toLong() }
        require(depth <= MAX_NBT_DEPTH) { "Custom data can nest at most $MAX_NBT_DEPTH deep." }
        require(size <= MAX_NBT_SIZE) { "Custom data can hold at most $MAX_NBT_SIZE values." }
    }
}

internal fun Set<ComponentTest>.requireOneOfEachTest() {
    val kinds = map { (it as? ComponentTest.Present)?.type ?: it::class }
    require(kinds.distinct().size == size) { "Each component can be tested once." }
}
