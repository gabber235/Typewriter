package com.typewritermc.engine.stored

import com.typewritermc.authoring.root
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.CalendarEventEntry
import com.typewritermc.engine.events.CalendarMoment
import com.typewritermc.engine.events.DeadlineEventEntry
import com.typewritermc.engine.events.DeadlinePassed
import com.typewritermc.engine.events.VariableChanged
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.RuleInput
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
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
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toResourceId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.launch
import skirout.editor.v1.stored.StoredOutcome
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue
import java.util.concurrent.ConcurrentHashMap
import kotlin.reflect.KClass
import kotlin.reflect.safeCast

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
    val starts = starts(published)
    val heard = Heard(scope, outcomes, published, ::ownerKey, starts)
    return listOf(source(Added::class), source(Changed::class), source(Removed::class)) +
        heard.source(VariableChanged::class, VariableEventEntry::class, ::VariableChanged) +
        heard.source(DeadlinePassed::class, DeadlineEventEntry::class, ::DeadlinePassed) +
        heard.source(
            CalendarMoment::class,
            CalendarEventEntry::class,
        ) { event, resource, _, refused, _, path -> CalendarMoment(event, resource, refused, path) }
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

/** What this engine hears of the work the realm did for events: for the players it holds, and as [starts] for nobody. */
internal class Heard(
    private val scope: CoroutineScope,
    private val outcomes: Flow<StoredOutcome>,
    private val published: (ResourceIdentity<Entry>) -> Entry?,
    private val ownerKey: (Identity) -> DataValue,
    private val starts: ServerStarts?,
) {
    /** Tells what the realm made of an entry of type [S], to the player it was for or to nobody. */
    fun <E : SubscribedEvent<*>, S : StartsOnServer> source(
        seenAs: KClass<E>,
        entries: KClass<S>,
        seen: (S, ResourceId, Protagonist?, refused: String?, given: Map<String, String>, path: InstancePath) -> E,
    ) = object : Source<E, S> {
        override val event = seenAs
        override val subscription = entries

        override fun subjects(
            subscription: S,
            held: Set<Identity>,
            shape: EventShape<E>?,
        ): Set<Identity?> = super.subjects(subscription, held, shape) + null

        override fun open(sink: Sink<E>) =
            object : Serving<S> {
                private val keys = ConcurrentHashMap.newKeySet<EventKey<S>>()
                private val job = scope.launch { outcomes.collect(::tell) }

                private fun tell(outcome: StoredOutcome) {
                    val id = ResourceIdentity<Entry>(outcome.entry.toResourceId(), InstancePath(outcome.path.segments))
                    val entry = entries.safeCast(published(id)) ?: return
                    val given = outcome.given.associate { it.name to PortableValue.serializer.toJsonCode(it.value) }
                    keys
                        .mapNotNullTo(linkedSetOf()) { it.subject as? Protagonist }
                        .filter { ownerKey(it) == outcome.owner }
                        .forEach { sink.decide(seen(entry, id.resource, it, outcome.refused, given, id.path), null) }
                }

                override fun changed(
                    opened: Set<EventKey<S>>,
                    closed: Set<EventKey<S>>,
                ) {
                    keys -= closed
                    keys += opened
                    closed.forNobody().forEach { starts?.leave(it) }
                    opened.forNobody().forEach { event ->
                        starts?.serve(event) { sink.decide(seen(event, it.event, null, it.refused, it.given, it.path), null) }
                    }
                }

                override fun close() {
                    keys.toSet().forNobody().forEach { starts?.leave(it) }
                    job.cancel()
                }
            }
    }

    private fun <S : StartsOnServer> Set<EventKey<S>>.forNobody(): List<S> = filter { it.subject == null }.map { it.subscription }
}
