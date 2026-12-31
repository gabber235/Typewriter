package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.observation.MirrorsOf
import com.typewritermc.engine.observation.ObservedSubjects
import com.typewritermc.engine.observation.SharedHere
import com.typewritermc.engine.observation.Wanted
import com.typewritermc.engine.observation.wantedName
import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.BookApplies
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.ProviderVersion
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.engine.values.answerOf
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.Source
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/**
 * That [source] is served [key]. Its value never changes: a read of it is what demands the key, so the source is told
 * the key opened when a read first reaches it and closed once no read has for the demand's grace.
 */
internal data class Serves(
    val source: Source<*, *>,
    val key: EventKey<Any>,
) : InputKey<EngineState, Unit> {
    override fun read(environment: EngineState) = Unit
}

/** The published entries of [type], with [about] only those about that event. */
internal data class EntriesOf(
    val type: KClass<out Entry>,
    val about: KClass<out Event>?,
) : Query<EngineState, List<PublishedEntry<*>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<PublishedEntry<*>> = reads.read(AppliedContent).entries(type, about)
}

/**
 * Whether the published entry [entry] applies to [subject]: its book's condition holds for the subject's protagonist, a
 * session asking about its own. An entry the publication no longer holds applies to nobody; one whose book is not known,
 * and any subject without a protagonist, such as an engine or none, gets it.
 */
internal data class AppliesTo(
    val entry: ResourceIdentity<*>,
    val subject: Identity?,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean {
        val published = reads.read(AppliedContent).entry(entry) ?: return false
        val book = published.book ?: return true
        val protagonist =
            when (subject) {
                is Protagonist -> subject
                is Session -> subject.protagonist
                else -> return true
            }
        return reads.read(BookApplies(book, protagonist))
    }
}

/**
 * The keys some handler of [plans] could run for on [source]: per handler, each subscription it uses with each held
 * subject of [subjectType] (or none for an event without a subject) it could run for. Each key it finds is read as
 * [Serves], so the keys are the source's demand in the graph.
 */
internal data class ServedKeys(
    val source: Source<*, *>,
    val plans: List<HandlerPlan<*>>,
    val shape: EventShape<*>?,
    val bindings: EventBindings,
) : Query<EngineState, Set<EventKey<Any>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<EventKey<Any>> {
        val held = reads.read(HeldSubjects) + reads.read(ThisEngine)
        val keys =
            plans.flatMapTo(linkedSetOf()) { plan ->
                val subscriptions: List<Any> =
                    when (val subscription = plan.subscription) {
                        null -> listOf(Unit)
                        is HandlerSubscription.Object -> listOf(subscription.instance)
                        is HandlerSubscription.Entries -> reads.read(EntriesOf(subscription.type, null)).map { it.entry }
                    }
                subscriptions.flatMap { subscription ->
                    source
                        .subjectsFor(subscription, held, shape)
                        .filter { subject -> plan.couldRun(source.event, subject, shape, bindings, subscription) }
                        .map { subject -> EventKey(subject, subscription) }
                }
            }
        keys += observedElsewhere(held)
        keys.forEach { reads.read(Serves(source, it)) }
        return keys
    }

    /** The keys other engines observe of a shared source, whether or not a handler here could run for them. */
    context(reads: QueryReads<EngineState>)
    private fun observedElsewhere(held: Set<Identity>): List<EventKey<Any>> {
        val event = source.event.wantedName
        if (source.subscription != Unit::class || event !in reads.read(SharedHere)) return emptyList()
        val observed = reads.read(ObservedSubjects(event)) intersect held
        if (observed.isEmpty()) return emptyList()
        return source
            .subjectsFor(Unit, held, shape)
            .filter { it == null || it in observed }
            .map { EventKey(it, Unit) }
    }
}

/**
 * What the rules of [plans] want of other engines: the [events] no source here raises, each about whom this engine holds
 * together with another one and a rule could run for.
 */
internal data class RuleWants(
    val plans: List<HandlerPlan<*>>,
    val events: List<KClass<out Event>>,
    val shapes: Map<KClass<out Event>, EventShape<*>>,
    val bindings: EventBindings,
) : Query<EngineState, Set<Wanted.Events>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<Wanted.Events> =
        events.flatMapTo(linkedSetOf()) { event ->
            val shape = shapes[event]
            val kind = shape?.subjectType ?: return@flatMapTo emptyList()
            reads
                .read(HeldSubjects)
                .filter { kind.isInstance(it) && isElsewhere(it) && reads.read(CouldRun(plans, event, it, shape, bindings)) }
                .map { Wanted.Events(event.wantedName, it) }
                // Reading the answers is what asks for them.
                .onEach { wanted -> answerOf { reads.read(MirrorsOf(wanted)) } }
        }

    context(reads: QueryReads<EngineState>)
    private fun isElsewhere(subject: Identity): Boolean =
        (answerOf { reads.read(HoldsOf(subject)) } as? RuleAnswer.Ready)
            ?.value
            ?.elsewhere
            .orEmpty()
            .isNotEmpty()
}

@Suppress("UNCHECKED_CAST")
internal fun Source<*, *>.subjectsFor(
    subscription: Any,
    held: Set<Identity>,
    shape: EventShape<*>?,
): Set<Identity?> = (this as Source<Event, Any>).subjects(subscription, held, shape as EventShape<Event>?)

/**
 * Whether this handler could run for an occurrence of [event] about [subject]: each required candidate has a published
 * entry that applies to it. Of a candidate the occurrence can only mean one entry for, that one is [meant].
 */
context(reads: QueryReads<EngineState>)
internal fun HandlerPlan<*>.couldRun(
    event: KClass<out Event>,
    subject: Identity?,
    shape: EventShape<*>?,
    bindings: EventBindings,
    subscription: Any? = null,
    meant: (Param.Candidate) -> PublishedEntry<*>? = { null },
): Boolean {
    val layout = bindings.availableLayout(this, shape) ?: return false
    layout.providerIds.forEach { reads.read(ProviderVersion(it)) }
    // Who comes and goes changes nothing for a handler that asks for nobody, which counts with thousands of entries.
    val held = if (layout.asksWhoIsHere(subject)) reads.read(HeldSubjects) else emptySet()
    val contexts = layout.contexts(subject, held, reads.read(ThisEngine), RunReads(EngineStoredReads(reads)))
    return contexts.any { context ->
        candidateCombinations { param ->
            val entries = meant(param)?.let(::listOf) ?: reads.read(EntriesOf(param.entry, if (param.ofEvent) event else null))
            entries.filter {
                param.matches(it, subscription) &&
                    when (val answer = answerOf { reads.read(AppliesTo(it.id, context.subject)) }) {
                        is RuleAnswer.Ready -> answer.value
                        RuleAnswer.Pending -> true
                    }
            }
        }.any { candidates -> context.possible(layout.addresses(candidates)) }
    }
}

internal fun Param.Candidate.matches(
    published: PublishedEntry<*>,
    subscription: Any?,
): Boolean = !ofSubscription || published.entry == subscription

/** Whether [published] is an entry that [event] is for. */
internal fun Param.Candidate.matches(
    published: PublishedEntry<*>,
    event: Event,
): Boolean =
    matches(published, (event as? SubscribedEvent<*>)?.subscription) &&
        (!ofSubscription || event !is OfUse || published.id.path == event.path)

/**
 * Whether some handler of [plans] could run for an occurrence of [event] about [subject]: it takes the event, and each
 * of its required candidates has a published entry that applies to the subject. What an engine follows for an event it
 * raises itself, such as a protagonist's leave, is demanded only while this holds.
 */
internal data class CouldRun(
    val plans: List<HandlerPlan<*>>,
    val event: KClass<out Event>,
    val subject: Identity,
    val shape: EventShape<*>?,
    val bindings: EventBindings,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean =
        plans.any { it.event.java.isAssignableFrom(event.java) && it.couldRun(event, subject, shape, bindings) }
}
