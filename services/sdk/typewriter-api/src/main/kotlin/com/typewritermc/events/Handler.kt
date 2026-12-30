package com.typewritermc.events

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.TypedPath
import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.types.ResourceId
import java.util.Objects
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.coroutineContext
import kotlin.reflect.KClass
import kotlin.reflect.KType

/**
 * Marks a function as a rule. An event or [Triggered] receiver selects an occurrence. A [Values] or stored receiver
 * selects a maintained computation, whose eligible bindings and result lifetime belong to its result policy.
 * Parameters say when and where it runs, and an occurrence rule's return type says its phase. A [Verdict] decides before the source
 * returns; `Unit` runs after the outcome was applied and may suspend; a [Live] value is what the event says of it.
 * KSP generates a [HandlerPlan] for it. The body
 * reads entry values through the generated accessors: bare on a [Triggered] receiver, on the candidate otherwise.
 *
 * ```kotlin
 * @Rule
 * suspend fun Triggered<SimpleMessageActionEntry>.send(chat: HasChat) {
 *     chat.send(message())
 *     complete()
 * }
 * ```
 */
@Target(AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.BINARY)
annotation class Rule(
    val onTimeout: Timeout = Timeout.Pass,
)

/** The verdict when waiting for an input exhausts the occurrence or tick budget. */
enum class Timeout { Pass, Deny }

/**
 * One parameter of a handler, as data: the runtime resolves each kind, computes demand from them, and places the
 * handler by them. A nullable parameter is [optional]: when it cannot be resolved the handler still runs with null.
 * Later layers add kinds with their resolvers.
 */
sealed interface Param {
    val optional: Boolean

    /** An event field selected by [role], or the unique matching identity when the role is omitted. */
    data class Identity(
        val type: KType,
        val role: String? = null,
    ) : Param {
        override val optional: Boolean get() = type.isMarkedNullable
    }

    /** An ordinary dependency resolved through the shared binding plan and declared providers. */
    data class Value(
        val name: String,
        val type: KType,
    ) : Param {
        override val optional: Boolean get() = type.isMarkedNullable
    }

    /**
     * One run per published entry of [entry] that applies to the subject. With [ofEvent], the entry's type argument is
     * the event, so `Candidate<CancelableEventEntry<E>>` only finds entries about the occurring event. With [ofSubscription],
     * the entry is the subscribed event's subscription type, so `Candidate<IntervalEventEntry>` on
     * `Tick<IntervalEventEntry>` only finds the entry the occurrence was emitted for. On a
     * watched formula, [watches] is the field of the entry it is about.
     */
    data class Candidate(
        val entryType: KType,
        val ofEvent: Boolean = false,
        val ofSubscription: Boolean = false,
        override val optional: Boolean = false,
        val name: String? = null,
        val watches: TypedPath<*, *>? = null,
    ) : Param {
        val entry: KClass<out Entry> get() = entryType.entryClass()
    }

    /**
     * The receiver of a handler on `Triggered<X>`: the step a [TriggeredEvent] of an [entry] fired into, built with the
     * engine's entry reader. KSP puts it first, ahead of the declared parameters.
     */
    data class Triggered(
        val entryType: KType,
    ) : Param {
        val entry: KClass<out Entry> get() = entryType.entryClass()
        override val optional: Boolean get() = false
    }

    /** Who caused the occurrence; an event without a cause skips the handler unless [optional]. */
    data class Origin(
        override val optional: Boolean = false,
    ) : Param

    /** The final outcome, so an after handler also sees denied events. */
    data object Outcome : Param {
        override val optional: Boolean = false
    }

    /** The subscription a subscribed event was opened for, such as a tick's interval. */
    data class Subscription(
        val type: KClass<*>,
        override val optional: Boolean = false,
    ) : Param
}

/**
 * The generated plan of one handler: which event it takes, its parameters as data, and how to call it. The plan is
 * the one source for resolution, demand, and placement; resolution itself is ordinary runtime code.
 */
sealed interface HandlerPlan<E : Event> : EnginePart {
    /** The event class it takes; for a generic handler, the bound every matching event implements. */
    val event: KClass<E>

    /** For a handler on `Triggered<X>`, the entry class X it runs for; null for any other handler. */
    val entry: KClass<out Entry>? get() = params.firstNotNullOfOrNull { (it as? Param.Triggered)?.entry }

    val params: List<Param>

    /**
     * The subscription type of a subscribed event receiver (`Tick<EveryTick>` names [HandlerSubscription.Object] of
     * `EveryTick`), or null for any other event. KSP writes it, so the runtime knows every (event, subscription type)
     * pair a handler uses without reflection; the handler only runs for occurrences of that subscription.
     */
    val subscription: HandlerSubscription? get() = null
}

/**
 * The subscription type a handler on a subscribed event uses, and how publication turns it into subscriptions: one
 * for a Kotlin object, one per published entry for an entry type.
 */
sealed interface HandlerSubscription {
    val type: KClass<*>

    /** A Kotlin object subscription: [instance] is its only subscription, present while its handler can run. */
    data class Object(
        val instance: Any,
    ) : HandlerSubscription {
        override val type: KClass<*> get() = instance::class
    }

    /** An entry subscription type: every published entry of [type] is one subscription. */
    data class Entries(
        override val type: KClass<out Entry>,
    ) : HandlerSubscription
}

/** A decision handler: pure, with a bounded wait for cold inputs. A handler that throws counts as [pass] and is logged. */
interface VerdictHandler<E : Event> : HandlerPlan<E> {
    val onTimeout: Timeout get() = Timeout.Pass

    suspend fun run(
        event: E,
        values: List<Any?>,
    ): Verdict
}

/**
 * A rule that returns a live value: what the event says of it, or null for no value. It runs on the thread that owns
 * the players at the end of the tick its event came in, once per key something reads, so it neither waits nor acts.
 *
 * The build refuses `suspend`, a parameter that acts on the game such as [HasChat], and one that is a live or stored
 * value: a value worked out from others belongs in a derive. It refuses null from a writer whose event and parameters do
 * not name every key, since nothing would say whose value is gone. The engine refuses the same when a provider between
 * them would lead there. What neither can see is the body: keep it to copying a value, since every player waits for it.
 */
interface LiveWriter<E : Event> : HandlerPlan<E> {
    /** The declaration id of the live type it writes. */
    val declaration: String

    fun write(
        event: E,
        values: List<Any?>,
    ): Live?
}

/** The realm commits the returned transaction and work completion atomically. */
interface StoredHandler<E : Event> : HandlerPlan<E> {
    suspend fun write(
        event: E,
        values: List<Any?>,
    ): com.typewritermc.stored.StoredCall?
}

/** An after handler: runs once the outcome was applied, may suspend. */
interface AfterHandler<E : Event> : HandlerPlan<E> {
    suspend fun run(
        event: E,
        values: List<Any?>,
    )
}

/**
 * A published entry a handler runs for, as the scope its generated accessors read through: `entry.cancel()` reads a
 * formula as a plain value for [subject] and [context]. [priority] is the [Priority] set closest to the entry, which its verdict
 * carries.
 */
class Candidate<out E : Entry>(
    override val resource: ResourceIdentity<E>,
    val entry: E,
    val priority: Int,
    override val subject: Identity?,
    override val context: Context,
    @property:GeneratedSdkApi
    override val reader: ResourceReader,
) : ConfiguredValues<E> {
    override fun toString(): String = "Candidate(${entry.name}, $subject)"
}

/**
 * One value an entry produces for the entries after it, by the [name] a formula reads it under and its [type]. The entry
 * that produced it is part of where it is kept, so entries with equal outputs never replace each other's.
 */
data class Output<T : Any>(
    val name: String,
    val type: KType,
) {
    fun of(value: T): Supplied<T> = Supplied(this, value)
}

/** The [value] an entry gave for one of its outputs. */
data class Supplied<T : Any>(
    val output: Output<T>,
    val value: T,
)

/**
 * What a chain carries from entry to entry. It is immutable, so the branches of a chain share what came before them and
 * none sees what another adds. It keeps three kinds of facts apart:
 *
 * - The records of the chain as a whole, one per type, such as the event that started it. A newer one replaces the older.
 * - The [outputs] of the entries it passed, by the entry that produced them. A later visit to an entry replaces all it
 *   produced before.
 * - What each link it followed [filled] in for the entry it led to. A later visit to an entry replaces it too, apart from
 *   what the entry produced.
 * - The [inputs] of the step it is at, by name. They end with the step.
 */
class Context private constructor(
    private val records: Map<KClass<*>, Any>,
    /** What each entry the chain passed produced on its latest visit, by the name of the output. */
    val outputs: Map<ResourceIdentity<*>, Map<String, Any>>,
    /** What the link the chain last took into each entry filled in, by the id of the input. One left empty is absent. */
    val filled: Map<ResourceIdentity<*>, Map<String, Any>>,
    /** What this step alone is given, by name, so two of one type stay apart. A null is a given input without a value. */
    val inputs: Map<String, Any?>,
) {
    /** This context with [record] added to those of the chain as a whole. */
    fun with(record: Any): Context = Context(records + (record::class to record), outputs, filled, inputs)

    /** This context with [value] given to this step as [name]. */
    fun withInput(
        name: String,
        value: Any?,
    ): Context = Context(records, outputs, filled, inputs + (name to value))

    /** This context after [producer] produced exactly [supplied], in place of all it produced on an earlier visit. */
    fun producing(
        producer: ResourceIdentity<*>,
        supplied: List<Supplied<*>>,
    ): Context {
        val named = supplied.associate { it.output.name to it.value }
        require(named.size == supplied.size) { "${producer.resource.value} gives one output twice: ${supplied.map { it.output.name }}." }
        return producing(producer, named)
    }

    /** As the other [producing], with each value under the name of its output. */
    fun producing(
        producer: ResourceIdentity<*>,
        values: Map<String, Any>,
    ): Context = Context(records, if (values.isEmpty()) outputs - producer else outputs + (producer to values), filled, inputs)

    /** This context on arrival at [entry] over a link that filled in exactly [values], in place of those of an earlier visit. */
    fun arrivingAt(
        entry: ResourceIdentity<*>,
        values: Map<String, Any?>,
    ): Context {
        val given = values.mapNotNull { (input, value) -> value?.let { input to it } }.toMap()
        return Context(records, outputs, if (given.isEmpty()) filled - entry else filled + (entry to given), inputs)
    }

    /** What [producer] gave for [output] on its latest visit, or null when it gave nothing of that name and type. */
    @Suppress("UNCHECKED_CAST")
    fun <T : Any> output(
        producer: ResourceIdentity<*>,
        output: Output<T>,
    ): T? = outputs[producer]?.get(output.name)?.takeIf { (output.type.classifier as? KClass<*>)?.isInstance(it) == true } as T?

    /** What the next step receives: all of this but the inputs, which were for this step alone. */
    fun forNextStep(): Context = if (inputs.isEmpty()) this else Context(records, outputs, filled, emptyMap())

    /** The record of [type], or null. */
    @Suppress("UNCHECKED_CAST")
    fun <T : Any> get(type: KClass<T>): T? = records[type] as T?

    /** Every record of the chain as a whole, oldest type first. Outputs and inputs are not among them. */
    val all: Collection<Any> get() = records.values

    override fun equals(other: Any?): Boolean =
        other is Context && other.records == records && other.outputs == outputs && other.filled == filled && other.inputs == inputs

    override fun hashCode(): Int = Objects.hash(records, outputs, filled, inputs)

    override fun toString(): String = "Context(${records.values}, outputs=$outputs, filled=$filled, inputs=$inputs)"

    companion object {
        val EMPTY: Context = Context(emptyMap(), emptyMap(), emptyMap(), emptyMap())
    }
}

/**
 * Where after handlers and follow ups queue the events they emit. The engine puts one in the coroutine context of
 * every after run, so [emit] needs no parameter and a verdict, which runs inline, cannot reach it.
 */
interface Emitter : CoroutineContext.Element {
    /** Queues [event]; it is decided after the current one finishes. */
    fun emit(event: Event)

    /** Sends [event] to the holders of its subject that [to] names and waits for what they did. */
    suspend fun send(
        event: Event,
        to: SendTo,
    ): SendResult

    override val key: CoroutineContext.Key<*> get() = Key

    companion object Key : CoroutineContext.Key<Emitter>
}

/**
 * Queues [event] from an after handler or a follow up; decided after the current event finishes, on every engine that
 * holds its subject.
 *
 * The event is for the connections its subject has now. It is dropped when one of them quits, moves to another engine or
 * connects again before the event runs, and so is an event about its own player that a rule emits after waiting through
 * that. Store what must still arrive. Two rules that each emit an event make two events, also when those are equal.
 */
suspend fun emit(event: Event) {
    val emitter = checkNotNull(coroutineContext[Emitter]) { "Events are emitted from after handlers and follow ups only." }
    emitter.emit(event)
}

@Suppress("UNCHECKED_CAST")
private fun KType.entryClass(): KClass<out Entry> {
    val type = classifier as? KClass<*> ?: error("An entry binding requires a concrete class")
    require(Entry::class.java.isAssignableFrom(type.java)) { "An entry binding must name an Entry" }
    return type as KClass<out Entry>
}
