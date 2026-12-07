package com.typewritermc.playtest

/**
 * A source of the event an attempt waited on was still open on the engine of its Paper once the engine's close limit,
 * its demand grace and one expiry period, passed after the wait began. [report] names each such source and the keys
 * it serves. The attempt fails.
 */
class SourceStillOpen internal constructor(
    val report: String,
) : AssertionError(report)
