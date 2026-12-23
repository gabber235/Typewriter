package com.typewritermc.engine.delivery

import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withTimeoutOrNull
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration.Companion.seconds

/** The events this engine's parts let panel users send, and who may. Whatever is not clearly allowed is refused. */
internal class ExposedActions(
    exposed: List<ExposedEvent<*>>,
) {
    private val checks = exposed.groupBy { it.event }

    fun exposes(event: Event): Boolean = event::class in checks

    /** Whether every part that exposes [event] permits [request]. A check that fails or takes too long does not. */
    suspend fun permits(
        event: Event,
        request: ActionRequest,
    ): Boolean {
        val declared = checks[event::class] ?: return false
        return try {
            // The caller is counted as work while it asks.
            @Suppress("ForbiddenMethodCall/engineWaits")
            withTimeoutOrNull(CHECK_WITHIN) {
                declared.all {
                    @Suppress("UNCHECKED_CAST")
                    (it as ExposedEvent<Event>).permits(event, request)
                }
            } ?: false
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            // A wait the check gave up on is a failed check; the end of this chain is not.
            if (failure is CancellationException) currentCoroutineContext().ensureActive()
            log.log(Level.WARNING, "The permission check of ${event::class.simpleName} failed and refuses it.", failure)
            false
        }
    }

    private companion object {
        val CHECK_WITHIN = 5.seconds
        val log: Logger = Logger.getLogger(ExposedActions::class.java.name)
    }
}
