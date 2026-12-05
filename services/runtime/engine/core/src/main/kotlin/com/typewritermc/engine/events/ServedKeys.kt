package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.Source
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/** What the engine graph reads: the content this engine applied and the sessions it holds. */
data class EngineState(
    val content: EngineContent,
    val held: Set<Session>,
)

/** The applied content, which changes with each publication. */
internal data object AppliedContent : InputKey<EngineState, EngineContent> {
    override fun read(environment: EngineState): EngineContent = environment.content
}

/** The subjects this engine holds: each session it claims and each protagonist of one. */
internal data object HeldSubjects : InputKey<EngineState, Set<Identity>> {
    override fun read(environment: EngineState): Set<Identity> = environment.held.flatMapTo(linkedSetOf()) { listOf(it, it.protagonist) }
}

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

/** Whether the published entry [entry] applies to [subject]. */
internal data class AppliesTo(
    val entry: ResourceId,
    val subject: Identity?,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean {
        val content = reads.read(AppliedContent)
        return content.entry(entry)?.let { content.applies(it, subject) } ?: false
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
    val subjectType: KClass<out Identity>?,
) : Query<EngineState, Set<EventKey<Any>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<EventKey<Any>> {
        val subjects: List<Identity?> = subjectType?.let { kind -> reads.read(HeldSubjects).filter(kind::isInstance) } ?: listOf(null)
        val keys =
            plans.flatMapTo(linkedSetOf()) { plan ->
                val subscriptions: List<Any> =
                    when (val subscription = plan.subscription) {
                        null -> listOf(Unit)
                        is HandlerSubscription.Object -> listOf(subscription.instance)
                        is HandlerSubscription.Entries -> reads.read(EntriesOf(subscription.type, null)).map { it.entry }
                    }
                subjects
                    .filter { plan.couldRun(source.event, it) }
                    .flatMap { subject -> subscriptions.map { EventKey(subject, it) } }
            }
        keys.forEach { reads.read(Serves(source, it)) }
        return keys
    }
}

/** Whether this handler could run for an occurrence of [event] about [subject]: each required candidate has an entry that applies to it. */
context(reads: QueryReads<EngineState>)
private fun HandlerPlan<*>.couldRun(
    event: KClass<out Event>,
    subject: Identity?,
): Boolean =
    params.filterIsInstance<Param.Candidate>().filterNot { it.optional || it.ofSubscription }.all { param ->
        reads.read(EntriesOf(param.entry, if (param.ofEvent) event else null)).any { reads.read(AppliesTo(it.id, subject)) }
    }
