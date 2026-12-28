package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.orNull
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.Candidate
import com.typewritermc.events.Rule
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.VariableContext
import com.typewritermc.events.VariableLinks
import com.typewritermc.events.VariableSubscriber
import com.typewritermc.events.WhenServerOff
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Runs its changes on the realm for every change of [variable], a clear included, while [condition] holds and the book
 * applies to the player it is kept for. A variable everyone shares has no player, so there the book is not asked.
 * Afterwards it starts its links: for that player, or once on one server when everyone shares it.
 */
@TypewriterType(id = "423a1a1b89954cbcb84b76672ea53d80")
@TypewriterDisplay(name = "Variable Event", description = "Starts its links when a variable changes.", icon = "mdi:variable")
data class VariableEventEntry<K, T>(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val variable: Ref<VariableLinks.Subscriber, StoredVariable>,
    override val condition: Var<Boolean, VariableContext<T>> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, VariableContext<T>> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
    override val server: Engine? = null,
    override val whenOff: WhenServerOff = WhenServerOff.Skip,
) : Linking,
    StartsOnServer,
    VariableSubscriber<T>

/**
 * An event's value type is the one its variable holds, so `value` and `previous` read as that. Its key is that of the
 * variable, which is who its links run for.
 */
@TypewriterDynamicProvider
object VariableEventDynamic : DynamicProvider {
    override fun Dynamics.register() {
        bind(VariableEventEntryBind.K) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeArgument(0))
        }
        bind(VariableEventEntryBind.T) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeArgument(1))
        }
    }
}

/** The realm ran the entry [subscription] for a change of its variable, which is kept for [protagonist], or for everyone when null. */
@TypewriterType(id = "946a1fa511ba4ff8a2df58c960537cd0")
data class VariableChanged<S : Any>(
    override val subscription: S,
    val protagonist: Protagonist?,
    /** Why the realm refused the changes, or null when it made them. */
    val refused: String? = null,
) : SubscribedEvent<S>

@Rule
suspend fun VariableChanged<VariableEventEntry<*, *>>.start(entry: Candidate<VariableEventEntry<*, *>>) {
    entry.follow(refused?.let(::Refused) ?: Committed, *startedFor(protagonist))
}
