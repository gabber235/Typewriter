package com.typewritermc.playtest

/**
 * The failure a requirement declares its attempt ends with, judged once the attempt settled, for a failure that only
 * shows after the body, such as work its settle hangs. [describes] says what is expected, for the report of an attempt
 * that settled without it; [matches] tells whether a failure is the declared one.
 */
class ExpectedFailure(
    val describes: String,
    internal val matches: (Throwable) -> Boolean,
)

/**
 * How an attempt that ended with [failure], null for a clean settle, counts: with no declared failure, as it ended;
 * else the declared failure passes, a clean settle fails with [ExpectedFailureMissing], and any other failure stays the
 * attempt's failure.
 */
internal fun ExpectedFailure?.judged(failure: Throwable?): Throwable? =
    when {
        this == null -> failure
        failure == null -> ExpectedFailureMissing(describes)
        matches(failure) -> null
        else -> failure
    }

/** An attempt declared to fail as [expected] says settled without that failure. */
class ExpectedFailureMissing internal constructor(
    expected: String,
) : AssertionError("the attempt settled without the failure it declares: $expected")
