package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.orNull
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.Candidate
import com.typewritermc.events.DeadlineContext
import com.typewritermc.events.DeadlineLinks
import com.typewritermc.events.DeadlineScope
import com.typewritermc.events.DeadlineSubscriber
import com.typewritermc.events.Rule
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.VARIABLE_MOMENT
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
import kotlin.time.Instant

/**
 * Runs its changes on the realm once the [deadline] a value of [variable] says has passed, also while no server runs. A
 * write that moves the deadline postpones it, and one that takes it away cancels it. Afterwards it starts its links with
 * the keys and the value, which are the fields of `C`: for the player who is the key called `protagonist`, or once on one
 * server without such a key.
 */
@TypewriterType(id = "b86d2c0f4a7e4915a3d8e6f1709b5c24")
@TypewriterDisplay(name = "Deadline Event", description = "Runs once at the time set by a variable. If the " +
    "variable gives no time, nothing runs.", icon = "mdi:timer-check")
data class DeadlineEventEntry<C, T>(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val variable: Ref<DeadlineLinks.Subscriber, StoredVariable>,
    override val deadline: Var<Instant?, DeadlineScope<T>> = Var.Value(null),
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, DeadlineContext<T>> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
    override val server: Engine? = null,
    override val whenOff: WhenServerOff = WhenServerOff.Skip,
) : Linking,
    StartsOnServer,
    DeadlineSubscriber<T>

/** An event's value is that of its variable, so `value` reads as that, and so is what its links are given. */
@TypewriterDynamicProvider
object DeadlineEventDynamic : DynamicProvider {
    override fun Dynamics.register() {
        bind(DeadlineEventEntryBind.C) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeBeside(VARIABLE_MOMENT))
        }
        bind(DeadlineEventEntryBind.T) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeArgument(1))
        }
    }
}

/**
 * The realm ran the entry [subscription] because a deadline of its variable passed, for [protagonist], or for nobody when
 * null. Its links get [given], as [WaitingStart.given] says.
 */
@TypewriterType(id = "0e5b7c93d1f84a62b7a4c8d20f69e135")
data class DeadlinePassed<S : Any>(
    override val subscription: S,
    override val resource: ResourceIdentity<Entry>,
    val protagonist: Protagonist?,
    /** Why the realm refused the changes, or null when it made them. */
    val refused: String? = null,
    val given: Map<String, String> = emptyMap(),
) : SubscribedEvent<S>

@Rule
suspend fun DeadlinePassed<DeadlineEventEntry<*, *>>.start(entry: Candidate<DeadlineEventEntry<*, *>>) {
    entry.follow(refused?.let(::Refused) ?: Committed, given)
}

object DeadlineEventEntryAbout : Authoring {
    val about = DeadlineEventEntryDefinition.about { summary(expressions.variable.resource.fields.name) }
}
