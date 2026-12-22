package com.typewritermc.events

import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import kotlin.coroutines.coroutineContext
import kotlin.reflect.KClass

/** Which holders of an event's subject [send] is for, chosen once when it is sent. */
sealed interface SendTo {
    /** The one session the subject has, or the engine it is. A subject with several sessions is [SendResult.Ambiguous]. */
    data object Single : SendTo

    /** Every engine holding a session of the subject, once per engine. */
    data object Every : SendTo

    /** The engine holding [session], for a subject with several. */
    data class Connection(
        val session: Session,
    ) : SendTo
}

/** An engine an event was sent to and the subject's sessions it held then; none for an event about the engine itself. */
data class Recipient(
    val engine: EngineId,
    val sessions: Set<Session>,
)

/** How one recipient handled an event. */
sealed interface Delivered {
    data object Done : Delivered

    /** A verdict denied the event. */
    data class Denied(
        val reason: EventReason,
    ) : Delivered

    /** The event was allowed and no rule ran for it. */
    data object NotHandled : Delivered

    /** The event did not run, or a rule failed on it. */
    data class Failed(
        val reason: EventReason,
    ) : Delivered

    /** The event may have run: its engine stopped answering or restarted. It is never sent again for the caller. */
    data object Unknown : Delivered
}

/** What became of a sent event. */
sealed interface SendResult {
    /** One outcome per recipient; none when nobody holds the subject. */
    data class Answered(
        val outcomes: Map<Recipient, Delivered>,
    ) : SendResult

    /** The event was for one session and its subject has several. Nothing ran. */
    data class Ambiguous(
        val candidates: Set<Session>,
    ) : SendResult

    /** The event was sent to nobody. */
    data class Refused(
        val reason: EventReason,
    ) : SendResult
}

/**
 * Sends [event] from an after handler or a follow up to the engines that hold its subject and waits for what they did.
 * Each recipient runs it at most once. A caller that needs no answer uses [emit].
 */
suspend fun send(
    event: Event,
    to: SendTo = SendTo.Single,
): SendResult {
    val emitter = checkNotNull(coroutineContext[Emitter]) { "Events are sent from after handlers and follow ups only." }
    return emitter.send(event, to)
}

/** The events a panel user may send. The panel engine refuses every event no part of it names here. */
interface ExposedEvents : EnginePart {
    val events: Set<KClass<out Event>>
}
