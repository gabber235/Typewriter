package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.HeldSubjects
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
                if (!plan.couldRun(source.event)) return@flatMapTo emptyList()
                subjects.flatMap { subject -> subscriptions.map { EventKey(subject, it) } }
            }
        keys.forEach { reads.read(Serves(source, it)) }
        return keys
    }
}

/** Whether this handler could run for an occurrence of [event]: each required candidate has a published entry. */
context(reads: QueryReads<EngineState>)
private fun HandlerPlan<*>.couldRun(event: KClass<out Event>): Boolean =
    params.filterIsInstance<Param.Candidate>().filterNot { it.optional || it.ofSubscription }.all { param ->
        reads.read(EntriesOf(param.entry, if (param.ofEvent) event else null)).isNotEmpty()
    }
