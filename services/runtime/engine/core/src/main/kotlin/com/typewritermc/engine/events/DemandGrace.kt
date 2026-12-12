package com.typewritermc.engine.events

import kotlin.time.Duration
import kotlin.time.TimeSource

/** How long a key stays demanded after nothing needs it any more, measured on [time]. */
data class DemandGrace(
    val grace: Duration,
    val time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
)
