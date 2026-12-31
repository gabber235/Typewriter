package com.typewritermc.events

import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.TypewriterRecordContract
import kotlin.reflect.KClass
import kotlin.reflect.KType

/**
 * Turns something outside Typewriter (a Paper event, a timer) into events, only for the keys some handler could run
 * for. A key is who an occurrence is for and what it was subscribed for ([EventKey]): a plain event's subscription is
 * [Unit], so its keys are the subjects a handler could run for; a subscribed event such as `Tick<S>` has one key per
 * subscription a handler uses, and no subject.
 *
 * The engine opens a source before its first wanted key, tells the returned [Serving] each net change of its keys in
 * the order the engine decided them, and closes it once its last key's grace passed, so a source never produces what no
 * handler uses. A source indexes its keys its own way (a timing wheel, a map by region); the engine a source runs on
 * supplies a helper for its own event system, so a plain source is mostly its conversion.
 */
interface Source<E : Event, S : Any> : EnginePart {
    /** The event class it produces, which decides which handlers' keys it serves. */
    val event: KClass<E>

    /** The subscription class its keys carry: [Unit] for a plain event, the subscription type for a subscribed one. */
    val subscription: KClass<S>

    /**
     * Selects observation subjects from held identities and this engine. A null subject observes one global stream.
     * Subscription metadata can restrict the event's broad subject type to its actual key roles.
     */
    fun subjects(
        subscription: S,
        held: Set<Identity>,
        shape: EventShape<E>?,
    ): Set<Identity?> = shape?.subjectType?.let { type -> held.filterTo(linkedSetOf(), type::isInstance) } ?: setOf(null)

    /**
     * An event of [subscription] to ask a live writer with before the source raised one, for a source whose event says
     * only that time passed. Null when an event means something happened. [resource] is what [EventKey.resource] is.
     */
    fun first(
        subscription: S,
        resource: ResourceIdentity<Entry>?,
    ): E? = null

    /** Starts producing into [sink]; the engine tells the returned [Serving] which keys to serve, starting with none. */
    fun open(sink: Sink<E>): Serving<S>
}

/** An open [Source], as the engine keeps it: told each net change of its keys, closed when none is left. */
interface Serving<S : Any> : AutoCloseable {
    /**
     * What the source serves changed: it stops serving [closed], and from now on it serves each key of [toServe] with that
     * subscription. Such a key is new, or one it serves already whose entry was published with other content. That is still
     * the same key: what the source counted or remembers for it goes on, unless the new content says otherwise, and a job
     * it runs for the key takes the place of the one before. Each call is one net change, so a key is never in both, and a
     * key closed was served.
     */
    fun changed(
        toServe: Map<EventKey, S>,
        closed: Set<EventKey>,
    )
}

/**
 * One key of a source: the [subject] an occurrence is for, null for an event without one, and the [subscription] it was
 * emitted for, [Unit] for a plain event. A published entry is known here by its [ResourceIdentity], so it keeps its key
 * when a creator edits it. The same key is what a handler's demand names across engines.
 */
data class EventKey(
    val subject: Identity?,
    val subscription: Any,
) {
    /** The published entry that the subscription is, or null for an object. An event of this key passes it on. */
    @Suppress("UNCHECKED_CAST")
    val resource: ResourceIdentity<Entry>? get() = subscription as? ResourceIdentity<Entry>
}

/**
 * Where a source hands each occurrence, with the player whose own doing it is as its origin, or null when it is nobody's.
 * [decide] runs the verdicts inline, on the caller's thread, merges them into
 * one outcome, and calls [apply] with it before returning, so the source can cancel or change what caused it. After
 * handlers and follow ups run later, once the outcome was applied.
 */
interface Sink<E : Event> {
    fun decide(
        event: E,
        origin: Origin?,
        apply: (Outcome<E>) -> Unit = {},
    )
}

/**
 * An event of a subscribed source: [subscription] is the subscription it was emitted for. The event carries it, so a
 * subscription is a catalog value like the event: an object that is a Typewriter type, or an entry.
 */
@TypewriterRecordContract
interface SubscribedEvent<S : Any> : Event {
    val subscription: S

    /**
     * The published entry that [subscription] is, as [EventKey.resource] gives it. An event of a source with entry
     * subscriptions overrides it: the event is for the entry it names, as that is published by the time its rules run.
     */
    val resource: ResourceIdentity<Entry>? get() = null
}

/**
 * A live object of one protagonist, such as their chat or their inventory. An entry whose handler asks for one needs a
 * player, so every link into it fills in who that is, as the input `protagonist`.
 */
interface OfProtagonist

/** A live object that can show a chat line to its protagonist. */
interface HasChat : OfProtagonist {
    fun send(message: String)
}

/** Selects an event's placement subject when it carries several identities. */
@Target(AnnotationTarget.PROPERTY)
@Retention(AnnotationRetention.BINARY)
annotation class EventSubject

/**
 * What the runtime needs to know of one event type without reflection: its subject and its identity fields. KSP
 * generates one per event; an event names one field per identity kind, so a handler's identity parameter has one
 * field to come from.
 */
interface EventShape<E : Event> : EnginePart {
    val event: KClass<E>
    val identityTypes: Map<String, KType>

    /**
     * The kind of identity the event is about, the type of its only identity field, or null for an event without a
     * subject; a source of the event is served per subject of this kind.
     */
    val subjectType: KClass<out Identity>? get() = null

    /** The identity the event is about: its only identity field, or null for an event without a subject. */
    fun subject(event: E): Identity?

    /** The present identities of the event keyed by their declared roles. */
    fun identities(event: E): Map<String, Identity>
}
