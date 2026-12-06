package com.typewritermc.playtest

import skirout.harness.v1.wire.PlayerEvent.Happened.WorkHung.Limit

/**
 * Work a plugin counted for a player outlasted its limit: it still ran 1 s of wall clock after it began, a stimulus
 * such as a rejoin or a content apply still ran 10 s after it began, or the player's work was still not quiet 20 ticks
 * into the attempt's settle, as a trigger cycle with no wait never is.
 * [report] names the work, the player, the tick after which it began and the limit. The framework never cancels the
 * work; it holds no more ticks, and the attempt fails.
 */
class WorkHung internal constructor(
    val report: String,
) : AssertionError(report) {
    internal constructor(player: String, work: String, beganAfter: Int, limit: Limit) :
        this(
            "$player's work \"$work\" began after tick $beganAfter and " +
                when (limit) {
                    Limit.SETTLE -> {
                        "was still not quiet 20 ticks into a settle; it was not cancelled, " +
                            "and $player stays out of the pool until its work is quiet."
                    }

                    Limit.STIMULUS -> {
                        "still ran 10 s later, a stimulus's limit; it was not cancelled."
                    }

                    else -> {
                        "still ran 1 s later; it was not cancelled."
                    }
                },
        )
}
