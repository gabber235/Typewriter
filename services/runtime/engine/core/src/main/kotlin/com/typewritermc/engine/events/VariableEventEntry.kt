package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.orNull
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.Candidate
import com.typewritermc.events.Rule
import com.typewritermc.events.RunsWhen
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.VARIABLE_CHANGE
import com.typewritermc.events.VariableContext
import com.typewritermc.events.VariableLinks
import com.typewritermc.events.VariableSubscriber
import com.typewritermc.events.WhenServerOff
import com.typewritermc.events.fields
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.about
import com.typewritermc.presentation.resource
import com.typewritermc.presentation.summary
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.WaitingStart
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Runs its changes on the realm for every change of [variable] that [runsWhen] means, while [condition] holds and the book
 * applies to its player, who is the key called `protagonist`. Without one there is nobody to ask. Afterwards it starts its
 * links with the keys, the value and the previous one: for that player, or once on one server. `C` is the record of those.
 *
 * When the variable holds fields, only a change of one that [condition] reads counts, or of any without a condition.
 */
@TypewriterType(id = "423a1a1b89954cbcb84b76672ea53d80")
@TypewriterDisplay(name = "Variable Event", description = "Reacts when a variable changes or an override " +
    "starts or ends.", icon = "mdi:variable")
data class VariableEventEntry<C, T>(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val variable: Ref<VariableLinks.Subscriber, StoredVariable>,
    override val runsWhen: RunsWhen = RunsWhen.ReadsDifferently,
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
 * An event's value type is the one its variable holds, so `value` and `previous` read as that. What it gives follows from
 * the content of the variable too, which knows the names of the keys.
 */
@TypewriterDynamicProvider
object VariableEventDynamic : DynamicProvider {
    override fun Dynamics.register() {
        bind(VariableEventEntryBind.C) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeBeside(VARIABLE_CHANGE))
        }
        bind(VariableEventEntryBind.T) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeArgument(1))
        }
    }
}

/**
 * The realm ran the entry [subscription] for a change of its variable, which was one for [protagonist], or for nobody when
 * null. Its links get [given], as [WaitingStart.given] says.
 */
@TypewriterType(id = "946a1fa511ba4ff8a2df58c960537cd0")
data class VariableChanged<S : Any>(
    override val subscription: S,
    override val resource: ResourceIdentity<Entry>,
    val protagonist: Protagonist?,
    /** Why the realm refused the changes, or null when it made them. */
    val refused: String? = null,
    val given: Map<String, String> = emptyMap(),
) : SubscribedEvent<S>

@Rule
suspend fun VariableChanged<VariableEventEntry<*, *>>.start(entry: Candidate<VariableEventEntry<*, *>>) {
    entry.follow(refused?.let(::Refused) ?: Committed, given)
}

object VariableEventEntryAbout : Authoring {
    val about = VariableEventEntryDefinition.about { summary(expressions.variable.resource.fields.name) }
}
