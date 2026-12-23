package com.typewritermc.engine.values.testing

import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.concurrent.atomic.AtomicReference
import kotlin.time.Duration
import kotlin.time.toJavaDuration

/**
 * A clock that starts at [start] and moves by [step] each time it is read, or only when the test adds to it. A runtime may
 * read it on another thread while the test adds to it.
 */
class TestClock(
    start: Instant = Instant.parse("2026-12-24T18:00:00Z"),
    private val step: Duration = Duration.ZERO,
) : Clock() {
    private val now = AtomicReference(start)

    override fun instant(): Instant = now.getAndUpdate { it + step.toJavaDuration() }

    operator fun plusAssign(passed: Duration) {
        now.updateAndGet { it + passed.toJavaDuration() }
    }

    override fun getZone(): ZoneId = ZoneOffset.UTC

    override fun withZone(zone: ZoneId): Clock = this
}
