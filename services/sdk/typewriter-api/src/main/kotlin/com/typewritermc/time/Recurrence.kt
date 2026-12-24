package com.typewritermc.time

import kotlin.time.Instant

/**
 * Moments that come back, such as every ten minutes or each Monday at nine. An extension adds a way to say them by
 * implementing this. The same arguments always give the same answer, so a realm that was down picks up where it was.
 */
interface Recurrence {
    /** The first moment after [moment], which is the moment before it or the moment the schedule was published. */
    fun next(moment: Instant): Instant

    /** The last moment up to and including [now], or [moment] when none came after it. It never walks through them all. */
    fun latest(
        moment: Instant,
        now: Instant,
    ): Instant
}
