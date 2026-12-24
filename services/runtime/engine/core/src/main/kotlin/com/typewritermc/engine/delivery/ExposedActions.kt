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
        return declared.allPermit(event::class.simpleName) {
            @Suppress("UNCHECKED_CAST")
            (it as ExposedEvent<Event>).permits(event, request)
        }
    }
}

/**
 * Whether every one of these parts [permits] what a panel user asks for, named [subject] in the log. A check that fails or
 * takes too long does not. The caller is counted as work, or serves a call, while it asks.
 */
suspend fun <T> List<T>.allPermit(
    subject: String?,
    permits: suspend (T) -> Boolean,
): Boolean =
    try {
        @Suppress("ForbiddenMethodCall/engineWaits")
        withTimeoutOrNull(CHECK_WITHIN) { all { permits(it) } } ?: false
    } catch (
        @Suppress("TooGenericExceptionCaught") failure: Exception,
    ) {
        // A wait the check gave up on is a failed check; the end of this chain is not.
        if (failure is CancellationException) currentCoroutineContext().ensureActive()
        log.log(Level.WARNING, "The permission check of $subject failed and refuses it.", failure)
        false
    }

private val CHECK_WITHIN = 5.seconds
private val log: Logger = Logger.getLogger(ExposedActions::class.java.name)
