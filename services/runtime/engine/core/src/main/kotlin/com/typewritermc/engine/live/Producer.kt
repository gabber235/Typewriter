package com.typewritermc.engine.live

import com.typewritermc.engine.events.EventBindings
import com.typewritermc.engine.events.takes
import com.typewritermc.engine.events.valueFor
import com.typewritermc.events.Event
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.Source
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape

/** Who an event is about: its [subject], and each identity it names by its [roles]. */
internal data class EventAbout(
    val subject: Identity?,
    val roles: Map<String, Identity>,
) {
    val all: Set<Identity> = roles.values.toSet() + listOfNotNull(subject)
}

/**
 * One writer that can run on this engine for values of [live]. Its [source] is null when no source raises its event here
 * and the engine does, as it does for a session's arrival.
 */
internal class Producer(
    val writer: LiveWriter<*>,
    val live: LiveShape<*>,
    val source: Source<*, *>?,
    val shape: EventShape<*>?,
    val layout: EventBindings.Layout,
) {
    /**
     * Whether an event and the writer's identities say every key. Then the last of two events about the same identities
     * is all that counts, and otherwise only the value the writer gives says which key an event meant.
     */
    val namesWholeKey: Boolean =
        live.inputs.groupBy { it.type.classifier }.all { (kind, keys) ->
            val roles =
                shape
                    ?.identityTypes
                    .orEmpty()
                    .filterValues { it.classifier == kind }
                    .keys
            val given = writer.params.count { it is Param.Identity && it.type.classifier == kind }
            when {
                kind == Engine::class -> true
                keys.size == 1 -> given == 1 || (given == 0 && (roles.size == 1 || keys.single().name in roles))
                else -> keys.all { it.name in roles }
            }
        }

    /** The writer's parameters where it expects them, null when it cannot run, and pending while one is not known. */
    fun inputs(
        values: Map<String, Any?>,
        event: Event,
    ): RuleAnswer<List<Any?>?> =
        when (val answer = layout.peek(values)) {
            RuleAnswer.Pending -> RuleAnswer.Pending
            is RuleAnswer.Ready -> RuleAnswer.Ready(answer.value?.let { arranged(it, event) })
        }

    private fun arranged(
        resolved: List<Any?>,
        event: Event,
    ): List<Any?>? {
        val inputs = layout.indices.zip(resolved).toMap()
        return writer.params.mapIndexed { index, param ->
            if (param is Param.Subscription) param.valueFor(event) ?: if (param.optional) null else return null else inputs[index]
        }
    }

    /** Whether the writer takes [event] and it is of the kind this producer's source or shape stands for. */
    fun takes(event: Event): Boolean = writer.takes(event) && (shape?.event ?: source?.event)?.isInstance(event) != false

    /**
     * Whether a run with [inputs] on an event about [about] speaks of [key]. The writer's own identities say so before
     * the event's do, and one with the name of the key before others of its kind.
     */
    fun names(
        key: LiveKey<*>,
        inputs: List<Any?>,
        about: EventAbout,
    ): Names {
        val given =
            writer.params.zip(inputs).mapNotNull { (param, value) ->
                if (param is Param.Identity && value is Identity) param.role.orEmpty() to value else null
            }
        val raised = about.roles.toList().ifEmpty { listOfNotNull(about.subject).map { "" to it } }
        return key.identities
            .toList()
            .groupBy { it.second::class }
            .maxOf { (_, same) -> nearest(same, given, raised) }
    }

    /** How the nearest scope that names an identity of this kind speaks of [keys], which are all of one kind. */
    private fun nearest(
        keys: List<Pair<String, Identity>>,
        vararg scopes: List<Pair<String, Identity>>,
    ): Names {
        val kind = keys.first().second
        if (kind is Engine) return Names.This
        val scope =
            scopes.firstOrNull { scope -> scope.any { it.second::class == kind::class } } ?: return unnamed(keys, scopes.toList().flatten())
        val alike = scope.filter { it.second::class == kind::class }
        val (named, open) = keys.partition { (name, _) -> alike.any { it.first == name } }
        val said = alike.mapTo(hashSetOf()) { it.second }
        return when {
            !alike.containsAll(named) || (open.isNotEmpty() && open.none { it.second in said }) -> Names.Another
            open.isEmpty() || (keys.size == 1 && said.size == 1) -> Names.This
            else -> Names.Unclear
        }
    }

    /** Nothing names an identity of this kind. A session of a protagonist the event does not name is somebody else's. */
    private fun unnamed(
        keys: List<Pair<String, Identity>>,
        scope: List<Pair<String, Identity>>,
    ): Names {
        val protagonists = scope.map { it.second }.filterIsInstance<Protagonist>()
        val strangers = keys.map { it.second }.filterIsInstance<Session>().any { it.protagonist !in protagonists }
        return if (protagonists.isNotEmpty() && strangers) Names.Another else Names.Unclear
    }
}

/** Whether a run speaks of the key it was asked for: of this one, perhaps, or of another. */
internal enum class Names { This, Unclear, Another }

/** The subscriptions of the writer's event: one for a plain event or an object, one per entry [published] for an entry type. */
internal fun Producer.subscriptions(published: (HandlerSubscription.Entries) -> List<Any>): List<Any> =
    when (val subscription = writer.subscription) {
        null -> listOf(Unit)
        is HandlerSubscription.Object -> listOf(subscription.instance)
        is HandlerSubscription.Entries -> published(subscription)
    }

/** An event to run this writer with before its source raised one, or null when its event cannot be asked for. */
@Suppress("UNCHECKED_CAST")
internal fun Producer.firstEvent(subscription: Any): Event? = (source as Source<Event, Any>?)?.first(subscription)
