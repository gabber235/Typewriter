package com.typewritermc.engine.events

import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.SendResult
import com.typewritermc.identity.Identity
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.api.common.AttributeKey
import io.opentelemetry.api.common.Attributes
import java.util.concurrent.ConcurrentHashMap
import java.util.logging.Logger
import kotlin.reflect.KClass

/**
 * Makes every occurrence the event runtime drops visible: a log line naming the event, its subject and why, and one
 * count on the counter [DROPPED] with the event class as `typewriter.event`.
 */
class DroppedEvents(
    openTelemetry: OpenTelemetry,
) {
    private val counter =
        openTelemetry
            .meterBuilder("com.typewritermc.engine.events")
            .build()
            .counterBuilder(DROPPED)
            .setDescription("Occurrences that ran no handler, per event class.")
            .build()
    private val attributes = ConcurrentHashMap<KClass<out Event>, Attributes>()

    /** Records that [event], about [subject], ran no handler because no engine asked holds [subject]. */
    fun unheld(
        event: Event,
        subject: Identity,
    ) {
        val name = event::class.simpleName ?: event::class.java.name
        log.warning("Dropped $name about $subject: nobody asked holds it.")
        counter.add(1, attributes.computeIfAbsent(event::class) { Attributes.of(EVENT, name) })
    }

    /** Records that [event], about [subject], ran no handler because a connection it was for is gone or was replaced. */
    fun disconnected(
        event: Event,
        subject: Identity,
    ) {
        val name = event::class.simpleName ?: event::class.java.name
        log.info("Dropped $name about $subject: the connection it was for is gone.")
        counter.add(1, attributes.computeIfAbsent(event::class) { Attributes.of(EVENT, name) })
    }

    /** Records that [event], started for a publication the engine no longer runs, ran no handler. */
    fun replaced(event: Event) {
        val name = event::class.simpleName ?: event::class.java.name
        log.warning("Dropped $name: another publication replaced the one it was started for.")
        counter.add(1, attributes.computeIfAbsent(event::class) { Attributes.of(EVENT, name) })
    }

    /**
     * Records each recipient that did not take [event], which was emitted about [subject]. When it also [ranHere],
     * finding no other holder lost nothing.
     */
    fun forwarded(
        event: Event,
        subject: Identity,
        result: SendResult,
        ranHere: Boolean,
    ) {
        if (ranHere && result !is SendResult.Answered) return
        val lost =
            when (result) {
                is SendResult.Answered -> {
                    result.outcomes.values.filter { it is Delivered.Failed || it is Delivered.Unknown }
                }

                SendResult.NotHandled -> {
                    return unheld(event, subject)
                }

                is SendResult.Ambiguous, is SendResult.Refused -> {
                    listOf(result)
                }
            }
        val name = event::class.simpleName ?: event::class.java.name
        lost.forEach { why ->
            log.warning("$name about $subject has no known result on another engine: $why.")
            counter.add(1, attributes.computeIfAbsent(event::class) { Attributes.of(EVENT, name) })
        }
    }

    companion object {
        /** The counter of dropped occurrences. */
        const val DROPPED = "typewriter.event.dropped"

        private val EVENT: AttributeKey<String> = AttributeKey.stringKey("typewriter.event")
        private val log: Logger = Logger.getLogger(DroppedEvents::class.java.name)
    }
}
