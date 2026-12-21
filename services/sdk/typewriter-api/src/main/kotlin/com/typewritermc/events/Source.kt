package com.typewritermc.events

import com.typewritermc.identity.Identity
import com.typewritermc.types.TypewriterRecordContract
import kotlin.reflect.KClass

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

    /** Starts producing into [sink]; the engine tells the returned [Serving] which keys to serve, starting with none. */
    fun open(sink: Sink<E>): Serving<S>
}

/** An open [Source], as the engine keeps it: told each net change of its keys, closed when none is left. */
interface Serving<S : Any> : AutoCloseable {
    /**
     * The keys the source serves changed: it starts serving [opened] and stops serving [closed]. Each call is one net
     * change, so a key is never in both, a key opened is not served yet and a key closed was served.
     */
    fun changed(
        opened: Set<EventKey<S>>,
        closed: Set<EventKey<S>>,
    )
}

/**
 * One key of a source: the [subject] an occurrence is for, null for an event without one, and the [subscription] it was
 * emitted for, [Unit] for a plain event. The same key is what a handler's demand names across engines.
 */
data class EventKey<out S : Any>(
    val subject: Identity?,
    val subscription: S,
)

/**
 * Where a source hands each occurrence. [decide] runs the verdicts inline, on the caller's thread, merges them into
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
}

/**
 * Gives handlers the live engine object of an identity, such as a Paper player for a protagonist. The runtime checks
 * the object against the trait a handler asks for; null or the wrong type means the handler does not apply.
 *
 * A resolver never decides who a handler runs for: the runtime runs for the subjects this engine holds, and a resolver
 * only narrows a run that asks for a live trait to a subject with a live object on this host. A player online here whose
 * session another engine holds gets no run, though [live] finds them.
 */
interface LiveResolver<I : Identity> : EnginePart {
    val identity: KClass<I>

    fun live(identity: I): Any?
}

/** A live object that can show a chat line to its protagonist. */
interface HasChat {
    fun send(message: String)
}

/**
 * What the runtime needs to know of one event type without reflection: its subject and its identity fields. KSP
 * generates one per event; an event names one field per identity kind, so a handler's identity parameter has one
 * field to come from.
 */
interface EventShape<E : Event> : EnginePart {
    val event: KClass<E>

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
