// Paper must receive a verdict before its synchronous callback returns. This file owns that bounded blocking boundary.
@file:Suppress("ForbiddenImport/engineThreads")

package com.typewritermc.engine.events

import com.typewritermc.events.Timeout
import com.typewritermc.events.Verdict
import com.typewritermc.events.deny
import com.typewritermc.events.pass
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.atomic.AtomicLong
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.TimeSource

/**
 * A synchronous source needs an answer before its callback returns. Warm decisions run inline even when
 * other occurrences have used the tick's allowance. Only a suspended decision spends that allowance.
 */
internal class VerdictWindow(
    ticks: TickEnds?,
    private val allowance: Duration = 5.milliseconds,
) : AutoCloseable {
    private val clock = TimeSource.Monotonic

    @Volatile
    private var tick = AtomicLong(allowance.inWholeNanoseconds)
    private val reset = ticks?.each { tick = AtomicLong(allowance.inWholeNanoseconds) }

    fun occurrence(): Occurrence = Occurrence(if (reset == null) null else tick)

    inner class Occurrence internal constructor(
        private val shared: AtomicLong?,
    ) {
        private var deadline: TimeSource.Monotonic.ValueTimeMark? = null

        fun decide(
            timeout: Timeout,
            expired: () -> Unit = {},
            rule: suspend () -> Verdict,
        ): Verdict {
            within(rule)?.let { return it }
            expired()
            return when (timeout) {
                Timeout.Pass -> pass()
                Timeout.Deny -> deny()
            }
        }

        /** What [work] gives, or null when it was suspended for longer than the tick allows. */
        fun <T : Any> within(work: suspend () -> T): T? =
            runBlocking {
                val decision = async(start = CoroutineStart.UNDISPATCHED) { work() }
                if (decision.isCompleted) return@runBlocking decision.await()

                val start = clock.markNow()
                // Reserve the remaining wait while parked. Reentrant callbacks can still return warm answers.
                val reserved = shared?.getAndSet(0)?.nanoseconds ?: allowance
                val end = deadline ?: (start + reserved).also { deadline = it }
                val available = minOf(reserved, end - start)

                // The synchronous callback already owns the work. This timer only limits its wait.
                @Suppress("ForbiddenMethodCall/engineWaits")
                val answer =
                    try {
                        withTimeoutOrNull(available) { decision.await() }
                    } finally {
                        decision.cancel()
                        shared?.addAndGet((reserved - start.elapsedNow()).coerceAtLeast(Duration.ZERO).inWholeNanoseconds)
                    }
                answer.takeIf { start.elapsedNow() <= available }
            }
    }

    override fun close() {
        reset?.close()
    }
}
