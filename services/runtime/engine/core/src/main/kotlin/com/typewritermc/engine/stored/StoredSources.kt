package com.typewritermc.engine.stored

import com.typewritermc.authoring.root
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.reflect.KClass

/** Demand owns the observation. Closing it retires the last confirmed rows even across a disconnect. */
internal fun EngineStoredData.sources(
    scope: CoroutineScope,
    shapes: List<StoredShape<*>>,
): List<Source<*, *>> {
    val declarations = shapes.associateBy { (it.declaration as Declaration.Declared).type }
    fun <E : Event> source(type: KClass<E>) = object : Source<E, StoredSubscription> {
        override val event = type
        override val subscription = StoredSubscription::class

        override fun open(sink: Sink<E>) = object : Serving<StoredSubscription> {
            private val jobs = mutableMapOf<EventKey<StoredSubscription>, Job>()

            private fun deliver(events: List<Event>) {
                events.filter(type::isInstance).forEach { sink.decide(type.java.cast(it), null) }
            }

            override fun changed(opened: Set<EventKey<StoredSubscription>>, closed: Set<EventKey<StoredSubscription>>) {
                closed.forEach { jobs.remove(it)?.cancel() }
                for (key in opened) {
                    val shape = declarations.getValue(key.subscription.declaration)
                    val owner = key.subject ?: continue
                    val roles = shape.inputs.filter { (it.type.classifier as? KClass<*>)?.isInstance(owner) == true }
                    if (roles.isEmpty()) continue
                    jobs[key] = scope.launch {
                        for (role in roles) launch {
                            val tracking = StoredTracking()
                            val place = Place(shape.declaration, mapOf(role.name to Owner.One(owner)), ValuePath.root)
                            try {
                                confirmed(place).collect { (codec, query, view) ->
                                    deliver(tracking.advance(key, codec, view, query))
                                }
                            } finally {
                                deliver(tracking.close(key))
                            }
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
    return listOf(source(Added::class), source(Changed::class), source(Removed::class))
}
