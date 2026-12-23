package com.typewritermc.engine.live

import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.Serves
import com.typewritermc.engine.events.subjectsFor
import com.typewritermc.engine.values.Arrival
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.RuleLinkException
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

/** What works out a live type the engine makes this for itself, such as one a rule derives. */
internal interface WorkedOut {
    val name: String
    val declaration: String

    fun query(key: LiveKey<Live>): Query<EngineState, LiveAnswer<Live>>
}

/** What gives each live type its values on this engine, fixed for one deployment. */
class LiveProducers internal constructor(
    internal val written: List<Producer>,
    computed: List<ComputedLive<*>>,
    workedOut: List<WorkedOut> = emptyList(),
) {
    private val writers = written.groupBy { it.writer.declaration }
    private val computed = computed.associateBy { it.declaration }
    private val workedOut = workedOut.associateBy { it.declaration }

    init {
        // Writers of one type take turns by when their events happen. A worked out value holds always, so nothing can decide between two.
        val sources = computed.map { it.declaration } + workedOut.map { it.declaration } + writers.keys
        workedOut.forEach { work ->
            if (sources.count { it == work.declaration } > 1) {
                throw RuleLinkException("${work.name} works out a live type that more than one rule gives: only writers can share one.")
            }
        }
    }

    internal fun writers(declaration: String): List<Producer> = writers[declaration].orEmpty()

    @Suppress("UNCHECKED_CAST")
    internal fun <T : Live> query(key: LiveKey<T>): Query<EngineState, LiveAnswer<T>>? =
        (computed[key.declaration] as ComputedLive<T>?)?.query(key)
            ?: workedOut[key.declaration]?.query(key as LiveKey<Live>) as Query<EngineState, LiveAnswer<T>>?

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
        if (!key.identities.values.all { it.isHere() }) return LiveAnswer.Absent(Because.Tracking)
        val producers = reads.read(Producers)
        producers.query(key)?.let { return reads.read(it) }
        val writers = producers.writers(key.declaration)
        if (writers.isEmpty()) return LiveAnswer.Absent(Because.Tracking)
        writers.flatMap { it.keysFor(key) }.forEach { reads.read(it) }
        return reads.read(LiveRow(key))
    }

    /** A value that depends on itself has none. */
    override fun onCycle(members: Set<GraphKey<*>>): LiveAnswer<T> = LiveAnswer.Absent(Because.Value)
}

/** The deployment's producers. They never change, so no revision names this key. */
internal data object Producers : InputKey<EngineState, LiveProducers> {
    override fun read(environment: EngineState): LiveProducers = environment.producers
}

/** Whether a key naming this identity can have a value now: content always can, anyone else only while here. */
context(reads: QueryReads<EngineState>)
private fun Identity.isHere(): Boolean =
    when (this) {
        is Protagonist, is Session, is Engine -> reads.read(Arrival(this)) != null
        else -> true
    }

/**
 * The source keys this writer needs for [key]: its subscriptions, about the key's own subject when the event has one of
 * that kind. Only an event about somebody the key does not name needs everyone here.
 */
context(reads: QueryReads<EngineState>)
private fun Producer.keysFor(key: LiveKey<*>): List<Serves> {
    if (source == null) return emptyList()
    val engine = reads.read(ThisEngine)
    return subscriptions { reads.read(EntriesOf(it.type, null)).map { entry -> entry.entry } }
        .flatMap { subscription ->
            source
                .subjectsFor(subscription, key.identities.values.toSet() + engine, shape)
                .ifEmpty { source.subjectsFor(subscription, reads.read(HeldSubjects) + engine, shape) }
                .map { Serves(source, EventKey(it, subscription)) }
        }
}

/** What a writer said of a key, with when each identity of the key had come. It says nothing of one that came since. */
internal class LiveSample(
    val answer: LiveAnswer<*>,
    val arrivals: List<Long?>,
)

internal typealias EventShapes = Map<KClass<out Event>, EventShape<*>>
