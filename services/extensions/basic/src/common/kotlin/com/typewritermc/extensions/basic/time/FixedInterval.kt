package com.typewritermc.extensions.basic.time

import com.typewritermc.time.Recurrence
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

/** Runs once [every] so often, first one whole interval after it was published. */
@TypewriterType(id = "30c1dff25fbd46218895e77615b55079")
@TypewriterDisplay(name = "Fixed interval", description = "Runs at regular intervals, such as every " +
    "10 minutes.", icon = "mdi:timer-sync-outline")
data class FixedInterval(
    val every: Duration,
) : Recurrence {
    init {
        require(every in SHORTEST..LONGEST) { "An interval lasts from 1 second up to ${LONGEST.inWholeDays} days." }
        require(every.inWholeMilliseconds.milliseconds == every) { "An interval counts in whole milliseconds." }
    }

    override fun next(moment: Instant): Instant = moment + every

    override fun latest(
        moment: Instant,
        now: Instant,
    ): Instant {
        val passed = (now - moment).inWholeMilliseconds / every.inWholeMilliseconds
        return moment + (passed.coerceAtLeast(0) * every.inWholeMilliseconds).milliseconds
    }

    internal companion object {
        val SHORTEST = 1.seconds
        val LONGEST = 36_500.days
    }
}
