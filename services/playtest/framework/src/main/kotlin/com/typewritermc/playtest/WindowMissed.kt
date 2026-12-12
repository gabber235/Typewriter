package com.typewritermc.playtest

/**
 * An `eventually` window ran out of time with a check that never held, or a never check broke it.
 * [report] names each missed check and what the player last saw; [at] is the requirement line that
 * opened the window.
 */
class WindowMissed internal constructor(
    val report: String,
    val at: String?,
) : AssertionError(report)
