package com.typewritermc.engine.live

import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.EventBindings
import com.typewritermc.engine.events.Serves
import com.typewritermc.engine.events.subjectsFor
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.Source
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Because
import kotlin.reflect.KClass

/** A live type engine core works out from the graph instead of from an event, such as audience membership. */
interface ComputedLive<T : Live> : EnginePart {
    val declaration: String

    /** The query that answers [key], which reads whatever it depends on. */
    fun query(key: LiveKey<T>): Query<EngineState, LiveAnswer<T>>
}

/** One writer that can run on this engine, with the source of its event. */
internal class Producer(
    val writer: LiveWriter<*>,
    val source: Source<*, *>,
    val shape: EventShape<*>?,
    val layout: EventBindings.Layout,
)

/** What gives each live type its values on this engine, fixed for one deployment. */
class LiveProducers internal constructor(
    producers: List<Producer>,
    computed: List<ComputedLive<*>>,
) {
    private val writers = producers.groupBy { it.writer.declaration }
    private val computed = computed.associateBy { it.declaration }

    internal fun writers(declaration: String): List<Producer> = writers[declaration].orEmpty()

    @Suppress("UNCHECKED_CAST")
    internal fun <T : Live> query(key: LiveKey<T>): Query<EngineState, LiveAnswer<T>>? =
        (computed[key.declaration] as ComputedLive<T>?)?.query(key)

    internal companion object {
        val NONE = LiveProducers(emptyList(), emptyList())
    }
}

/** What writers last said of [key]. Until one ran for it there is no answer, never an absent one. */
internal data class LiveRow<T : Live>(
    val key: LiveKey<T>,
) : InputKey<EngineState, LiveAnswer<T>> {
    @Suppress("UNCHECKED_CAST")
    override fun read(environment: EngineState): LiveAnswer<T> =
        environment.live[key] as LiveAnswer<T>? ?: throw NotLoaded("The live value of ${key.identities}")
}

/**
 * The live value of [key] on this engine. Reading it is what demands it: a written value demands the events its writers
 * run on, so they are served only while something reads the value.
 */
data class LiveValue<T : Live>(
    val key: LiveKey<T>,
) : Query<EngineState, LiveAnswer<T>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<T> {
        val held = reads.read(HeldSubjects) + reads.read(ThisEngine)
        if (!key.identities.values.all { it.isHere(held) }) return LiveAnswer.Absent(Because.Tracking)
        val producers = reads.read(Producers)
        producers.query(key)?.let { return reads.read(it) }
        val writers = producers.writers(key.declaration)
        if (writers.isEmpty()) return LiveAnswer.Absent(Because.Tracking)
        writers.flatMap { it.keysFor(key, held) }.forEach { reads.read(it) }
        return reads.read(LiveRow(key))
    }

    /** A value that depends on itself has none. */
    override fun onCycle(members: Set<GraphKey<*>>): LiveAnswer<T> = LiveAnswer.Absent(Because.Value)
}

/** The deployment's producers. They never change, so no revision names this key. */
internal data object Producers : InputKey<EngineState, LiveProducers> {
    override fun read(environment: EngineState): LiveProducers = environment.producers
}

/** Whether a key naming this identity can have a value here: content always can, anyone else only while held. */
internal fun Identity.isHere(held: Set<Identity>): Boolean =
    when (this) {
        is Protagonist, is Session, is Engine -> this in held
        else -> true
    }

/** The source keys this writer needs for [key]: its subscriptions, about the key's own subject when the event has one. */
context(reads: QueryReads<EngineState>)
private fun Producer.keysFor(
    key: LiveKey<*>,
    held: Set<Identity>,
): List<Serves> =
    subscriptions { reads.read(EntriesOf(it.type, null)).map { entry -> entry.entry } }
        .flatMap { subscription ->
            val subjects = source.subjectsFor(subscription, held, shape)
            val own = subjects.filter { it in key.identities.values }
            own.ifEmpty { subjects }.map { Serves(source, EventKey(it, subscription)) }
        }

/** The subscriptions of the writer's event: one for a plain event or an object, one per entry [published] for an entry type. */
internal fun Producer.subscriptions(published: (HandlerSubscription.Entries) -> List<Any>): List<Any> =
    when (val subscription = writer.subscription) {
        null -> listOf(Unit)
        is HandlerSubscription.Object -> listOf(subscription.instance)
        is HandlerSubscription.Entries -> published(subscription)
    }

/** An event to run this writer with before its source raised one, or null when its event cannot be asked for. */
@Suppress("UNCHECKED_CAST")
internal fun Producer.firstEvent(subscription: Any): Event? = (source as Source<Event, Any>).first(subscription)

internal typealias EventShapes = Map<KClass<out Event>, EventShape<*>>
