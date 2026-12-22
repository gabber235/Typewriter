package com.typewritermc.engine.live

import com.typewritermc.engine.events.EventBindings
import com.typewritermc.engine.events.RunReads
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.identity.Identity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.Because
import java.util.logging.Level
import java.util.logging.Logger

/**
 * Runs the writers of demanded live values and puts what they say in the engine [graph].
 *
 * An event only marks its writers. They run at the end of the tick on the thread that ends it, so a writer runs once
 * per tick and key and sees what the tick left behind. A key demanded since the last tick end has no value yet, so its
 * writers run once for it whether or not their event came. A key nothing reads is never written.
 */
internal class LiveWriters(
    private val graph: EngineGraph,
    private val producers: LiveProducers,
    shapes: List<LiveShape<*>>,
    private val subjectOf: (Event) -> Identity?,
    private val identitiesOf: (Event) -> Map<String, Identity>,
) {
    private val shapes = shapes.associateBy { it.declaration }
    private val all = shapes.flatMap { producers.writers(it.declaration) }

    private val demanded = linkedSetOf<LiveKey<*>>()
    private val released = linkedSetOf<LiveKey<*>>()
    private val occurred = linkedMapOf<Pair<Producer, Event>, Unit>()

    /** The writers whose last run failed, so a writer that fails every tick is reported once. */
    private val failing = hashSetOf<LiveWriter<*>>()

    @Volatile
    private var owner: Thread? = null

    @Synchronized
    fun demandChanged(
        opened: Set<InputKey<*, *>>,
        closed: Set<InputKey<*, *>>,
    ): Boolean {
        val gained = opened.filterIsInstance<LiveRow<*>>().map { it.key }
        val lost = closed.filterIsInstance<LiveRow<*>>().map { it.key }
        demanded += gained
        demanded -= lost.toSet()
        released += lost
        released -= gained.toSet()
        return gained.isNotEmpty()
    }

    /** Marks the writers that take [event], which was allowed. */
    fun occurred(event: Event): Boolean {
        val taking = all.filter { it.takes(event) }
        if (taking.isEmpty()) return false
        synchronized(this) {
            taking.forEach { producer ->
                // The last of two equal events decides the order, as it does the value.
                occurred.remove(producer to event)
                occurred[producer to event] = Unit
            }
        }
        return true
    }

    /** Runs what is due and gives the rows to put in the graph: a value per written key, null for a key nothing reads. */
    fun run(): Map<LiveKey<*>, LiveAnswer<*>?> {
        owner = Thread.currentThread()
        val (events, keys, gone) =
            synchronized(this) {
                Triple(occurred.keys.toList(), demanded.toList(), released.toList()).also {
                    occurred.clear()
                    released.clear()
                }
            }
        if (events.isEmpty() && keys.isEmpty() && gone.isEmpty()) return emptyMap()
        val rows = LinkedHashMap<LiveKey<*>, LiveAnswer<*>?>()
        gone.forEach { rows[it] = null }
        val held = graph.state.subjects
        val wanted = keys.filter { key -> key.identities.values.all { it.isHere(held) } }
        val byType = wanted.groupBy { it.declaration }
        events.forEach { (producer, event) -> rows += producer.write(event, byType[producer.writer.declaration].orEmpty()) }
        wanted.filter { it !in rows && it !in graph.state.live }.forEach { rows += first(it) }
        return rows
    }

    /** Writes [key] now when this is the owner's thread and it has no value, so an inline reader never waits for a tick. */
    fun writeMissing(key: LiveKey<*>) {
        if (Thread.currentThread() !== owner || key in graph.state.live) return
        if (!key.identities.values.all { it.isHere(graph.state.subjects) }) return
        if (producers.writers(key.declaration).isNotEmpty()) graph.writeLive(first(key))
    }

    /** What the writers of [key] say without their event. A key no writer can be asked about has no value. */
    private fun first(key: LiveKey<*>): Map<LiveKey<*>, LiveAnswer<*>> {
        val answers =
            producers.writers(key.declaration).flatMap { producer ->
                producer
                    .subscriptions {
                        graph.state.content
                            .entries(it.type, null)
                            .map { entry -> entry.entry }
                    }.mapNotNull(producer::firstEvent)
                    .map { producer.write(it, listOf(key)) }
            }
        return answers.firstOrNull { key in it } ?: mapOf(key to LiveAnswer.Absent(Because.Tracking))
    }

    /** What this writer says of each of [keys] for [event]. A key it says nothing about keeps its value. */
    private fun Producer.write(
        event: Event,
        keys: List<LiveKey<*>>,
    ): Map<LiveKey<*>, LiveAnswer<*>> {
        val rows = LinkedHashMap<LiveKey<*>, LiveAnswer<*>>()
        val subject = subjectOf(event)
        for (key in keys) {
            if (key in rows) continue
            // An event about another subject of the same kind says nothing about this key.
            if (subject != null && key.identities.values.none { it == subject } &&
                key.identities.values.any { it::class == subject::class }
            ) {
                continue
            }
            layout
                .contexts(
                    subject,
                    key.identities.values.toSet(),
                    graph.state.engine,
                    RunReads(EngineStoredReads(graph)),
                    event,
                    identitiesOf(event),
                ).forEach { context -> answer(event, key, context)?.takeIf { it.first in keys }?.let { rows += it } }
        }
        return rows
    }

    @Suppress("UNCHECKED_CAST")
    private fun Producer.answer(
        event: Event,
        key: LiveKey<*>,
        context: EventBindings.BindingContext,
    ): Pair<LiveKey<*>, LiveAnswer<*>>? =
        try {
            val inputs = (layout.peek(context.values) as? RuleAnswer.Ready)?.value ?: return null
            val value = (writer as LiveWriter<Event>).write(event, arranged(inputs))
            failing -= writer
            if (value == null) {
                key to LiveAnswer.Absent(Because.Value)
            } else {
                (shapes.getValue(writer.declaration) as LiveShape<Live>).key(value) to LiveAnswer.Present(value)
            }
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            if (failing.add(
                    writer,
                )
            ) {
                log.log(Level.WARNING, "The live writer ${writer::class.simpleName} failed; its values stay as they were.", failure)
            }
            null
        }

    /** The resolved inputs where the writer's parameters expect them. */
    private fun Producer.arranged(inputs: List<Any?>): List<Any?> {
        val values = arrayOfNulls<Any?>(writer.params.size)
        layout.indices.zip(inputs).forEach { (index, value) -> values[index] = value }
        return values.asList()
    }

    private fun Producer.takes(event: Event): Boolean {
        if (!writer.event.isInstance(event)) return false
        val subscription = writer.subscription ?: return true
        val selected = (event as? SubscribedEvent<*>)?.subscription ?: return false
        return when (subscription) {
            is HandlerSubscription.Object -> subscription.instance == selected
            is HandlerSubscription.Entries -> subscription.type.isInstance(selected)
        }
    }

    private companion object {
        val log: Logger = Logger.getLogger(LiveWriters::class.java.name)
    }
}
