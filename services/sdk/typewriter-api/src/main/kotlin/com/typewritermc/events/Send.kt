package com.typewritermc.events

import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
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

    /** A rule gave [value], of type [expected], for the field [at]. Nothing is saved yet. */
    data class Filled(
        val at: ValueLocation,
        val expected: TypeUse,
        val value: DataValue,
    ) : Delivered

    /** A rule ran and had no value for the field it was asked to fill. */
    data class Unavailable(
        val reason: EventReason,
    ) : Delivered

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
    /** One outcome per recipient, of which there is at least one. */
    data class Answered(
        val outcomes: Map<Recipient, Delivered>,
    ) : SendResult

    /** Nobody that the event was for holds its subject. Nothing ran. */
    data object NotHandled : SendResult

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
 *
 * The event never reaches a connection that replaced a selected one: that recipient answers [Delivered.Failed]. An engine
 * selected for several sessions of the subject refuses the event for all of them when one was replaced. A rule whose own
 * player quit, moved or connected again while it waited gets [SendResult.Refused] for an event about that player.
 *
 * When one action must have one effect, name its target with [SendTo.Single] or [SendTo.Connection]. A rule that runs on
 * several engines sends once from each.
 */
suspend fun send(
    event: Event,
    to: SendTo = SendTo.Single,
): SendResult {
    val emitter = checkNotNull(coroutineContext[Emitter]) { "Events are sent from after handlers and follow ups only." }
    return emitter.send(event, to)
}

/**
 * An event a panel user may ask for. Exposing an event grants nothing: [permits] decides for each request, when the panel
 * engine takes it and again on the engine that runs it right before its rules do, so access revoked in between stops it.
 * An event without one, or whose check fails, is refused. A check that cannot tell must return false.
 *
 * The panel engine builds this part also when only game engines have rules for the event, as long as the source part it
 * is in needs no engine or plugin of its own. Its constructor may therefore only ask for what every engine has.
 */
interface ExposedEvent<E : Event> : EnginePart {
    val event: KClass<E>

    suspend fun permits(
        event: E,
        request: ActionRequest,
    ): Boolean
}

/**
 * An event from a plain source that other engines may observe as it happens. A subject cannot name an additional
 * subscription, so only sources with a Unit subscription can serve a watch. An engine with rules and no source
 * asks the engine that has one and holds the event's subject. That source then opens for them too, and each allowed
 * occurrence runs their after handlers. It never gives them a say in the outcome. An event without this part never
 * leaves the engine its source is on. What a rule emits or sends itself needs none.
 */
interface SharedEvent<E : Event> : EnginePart {
    val event: KClass<E>
}

/** Who asks for an exposed event, through which tab, and whom the event is about. */
data class ActionRequest(
    val origin: Origin,
    val subject: Identity,
)
