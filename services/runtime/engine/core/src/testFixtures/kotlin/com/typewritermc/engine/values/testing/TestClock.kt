package com.typewritermc.engine.values.testing

import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.time.Duration
import kotlin.time.toJavaDuration

/** A clock that starts at [now] and moves by [step] each time it is read, or only when the test adds to it. */
class TestClock(
    private var now: Instant = Instant.parse("2026-12-24T18:00:00Z"),
    private val step: Duration = Duration.ZERO,
) : Clock() {
    override fun instant(): Instant = now.also { this += step }

    operator fun plusAssign(passed: Duration) {
        now += passed.toJavaDuration()
    }

    override fun getZone(): ZoneId = ZoneOffset.UTC

    override fun withZone(zone: ZoneId): Clock = this
}
