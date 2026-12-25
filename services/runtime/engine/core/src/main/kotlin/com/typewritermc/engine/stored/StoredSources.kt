package com.typewritermc.engine.stored

import com.typewritermc.authoring.root
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.VariableChanged
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.RuleInput
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.toResourceId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import skirout.editor.v1.stored.StoredOutcome
import skirout.editor.v1.type_catalog.ValuePath
import java.util.concurrent.ConcurrentHashMap
import kotlin.reflect.KClass

/** Demand owns the observation. Closing it retires the last confirmed rows even across a disconnect. */
internal fun EngineStoredData.sources(
    scope: CoroutineScope,
    shapes: List<StoredShape<*>>,
    published: (ResourceIdentity<Entry>) -> Entry?,
): List<Source<*, *>> {
    val declarations = shapes.associateBy { (it.declaration as Declaration.Declared).type }

    fun <E : Event> source(type: KClass<E>) =
        object : Source<E, StoredSubscription> {
            override val event = type
            override val subscription = StoredSubscription::class

            override fun subjects(
                subscription: StoredSubscription,
                held: Set<Identity>,
                shape: EventShape<E>?,
            ): Set<Identity?> = declarations[subscription.declaration]?.subjects(held).orEmpty()

            override fun open(sink: Sink<E>) =
                object : Serving<StoredSubscription> {
                    private val jobs = mutableMapOf<EventKey<StoredSubscription>, Job>()

                    private fun deliver(events: List<Event>) {
                        events.filter(type::isInstance).forEach { sink.decide(type.java.cast(it), null) }
                    }

                    override fun changed(
                        opened: Set<EventKey<StoredSubscription>>,
                        closed: Set<EventKey<StoredSubscription>>,
                    ) {
                        closed.forEach { jobs.remove(it)?.cancel() }
                        for (key in opened) {
                            val shape = declarations.getValue(key.subscription.declaration)
                            val places = shape.queries(key)
                            if (places.isEmpty()) continue
                            jobs[key] =
                                scope.launch {
                                    val tracking = StoredTracking()
                                    try {
                                        confirmed { places }.collect { (codec, queries, view) ->
                                            deliver(tracking.advance(key, codec, view, queries))
                                        }
                                    } finally {
                                        deliver(tracking.close(key))
                                    }
                                }
                        }
                    }

                    override fun close() {
                        jobs.values.forEach { it.cancel() }
                        jobs.clear()
                    }
                }
        }
    return listOf(source(Added::class), source(Changed::class), source(Removed::class), variableSource(scope, published))
}

internal fun StoredShape<*>.subjects(held: Set<Identity>): Set<Identity?> =
    if (inputs.isEmpty()) setOf(null) else held.filterTo(linkedSetOf()) { owner -> inputs.any { it.accepts(owner) } }

private fun RuleInput.accepts(owner: Identity): Boolean {
    val keyType = if (type.classifier == Set::class) type.arguments.single().type else type
    return (keyType?.classifier as? KClass<*>)?.isInstance(owner) == true
}

private fun StoredShape<*>.queries(key: EventKey<StoredSubscription>): Set<Place> {
    if (inputs.isEmpty()) return setOf(Place(declaration, emptyMap(), ValuePath.root))
    val owner = key.subject ?: return emptySet()
    return inputs.mapNotNullTo(linkedSetOf()) { role ->
        if (role.accepts(owner)) {
            Place(declaration, mapOf(role.name to Owner.One(owner)), ValuePath.root)
        } else {
            null
        }
    }
}

/** Tells a held player what the realm made of a change of the variable an entry follows. */
private fun EngineStoredData.variableSource(
    scope: CoroutineScope,
    published: (ResourceIdentity<Entry>) -> Entry?,
) = object : Source<VariableChanged<*>, VariableEventEntry<*>> {
    override val event = VariableChanged::class
    override val subscription = VariableEventEntry::class

    override fun open(sink: Sink<VariableChanged<*>>) =
        object : Serving<VariableEventEntry<*>> {
            private val keys = ConcurrentHashMap.newKeySet<EventKey<VariableEventEntry<*>>>()
            private val job = scope.launch { outcomes.collect(::tell) }

            private fun tell(outcome: StoredOutcome) {
                val entry = published(ResourceIdentity(outcome.entry.toResourceId())) ?: return
                for (key in keys) {
                    val player = key.subject as? Protagonist ?: continue
                    if (key.subscription == entry && ownerKey(player) in outcome.owners) {
                        sink.decide(VariableChanged(key.subscription, player, outcome.refused), null)
                    }
                }
            }

            override fun changed(
                opened: Set<EventKey<VariableEventEntry<*>>>,
                closed: Set<EventKey<VariableEventEntry<*>>>,
            ) {
                keys -= closed
                keys += opened
            }

            override fun close() = job.cancel()
        }
}
