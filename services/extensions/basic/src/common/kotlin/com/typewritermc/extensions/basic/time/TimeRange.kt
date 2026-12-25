package com.typewritermc.extensions.basic.time

import com.typewritermc.formula.EvaluationTime
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration
import kotlin.time.Instant

/**
 * A stretch of time from [start] up to, but not including, [end]: a cooldown, a boost, a building time or an event. When
 * both are the same moment it is empty, so it is over the moment it starts and is never active.
 */
@TypewriterType(id = "abc04eb06ff44445a52fb613e379c67b")
data class TimeRange(
    val start: Instant,
    val end: Instant,
) {
    init {
        require(start <= end) { "A time range cannot end before it starts." }
    }
}

/** What formulas ask of a time range. Only the questions about this moment depend on the clock. */
@TypewriterFormulaProvider
object TimeRangeFormulas {
    val TimeRange.duration: Duration get() = end - start

    /** Whether it began, also once it is over. */
    fun TimeRange.started(
        @EvaluationTime now: Instant,
    ): Boolean = now >= start

    fun TimeRange.active(
        @EvaluationTime now: Instant,
    ): Boolean = now >= start && now < end

    fun TimeRange.ended(
        @EvaluationTime now: Instant,
    ): Boolean = now >= end

    /** The time since it started, from zero up to its duration. */
    fun TimeRange.elapsed(
        @EvaluationTime now: Instant,
    ): Duration = now.coerceIn(start, end) - start

    /** The time until it ends, from its duration down to zero. */
    fun TimeRange.remaining(
        @EvaluationTime now: Instant,
    ): Duration = end - now.coerceIn(start, end)

    /** How far it is, from 0 before it starts to 1 once it is over. */
    fun TimeRange.progress(
        @EvaluationTime now: Instant,
    ): Double =
        when {
            now >= end -> 1.0
            now <= start -> 0.0
            else -> (now - start) / duration
        }
}
