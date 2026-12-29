package com.typewritermc.engine.delivery

import com.typewritermc.events.Delivered
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Clock
import java.time.Instant
import kotlin.time.Duration
import kotlin.time.toKotlinDuration

/** The waits of events on their way, which end at a deadline or once the deployment is [stopping]. */
internal class Waits(
    private val clock: Clock,
    private val stopping: StateFlow<Boolean>,
) {
    fun left(deadline: Instant): Duration =
        java.time.Duration
            .between(clock.instant(), deadline)
            .toKotlinDuration()

    // Whoever waits here is counted as work: the send, or the chain it became.
    @Suppress("ForbiddenMethodCall/engineWaits")
    suspend fun <T : Any> before(
        deadline: Instant,
        wait: suspend () -> T?,
    ): T? = withTimeoutOrNull(left(deadline).coerceAtLeast(Duration.ZERO)) { wait() }

    /** What [wait] gives, or null once the deployment stops. */
    suspend fun <T : Any> untilStopping(wait: suspend () -> T): T? =
        merge(flow<T?> { emit(wait()) }, stopping.filter { it }.map { null }).first()

    /** Waits for [data], what a chain stored, and gives why its next step does not go on when that takes past [deadline]. */
    suspend fun behind(
        deadline: Instant,
        data: suspend () -> Unit,
    ): Delivered.Failed? {
        if (before(deadline) { untilStopping(data) } != null) return null
        return if (stopping.value) STOPPING else BEHIND
    }
}
