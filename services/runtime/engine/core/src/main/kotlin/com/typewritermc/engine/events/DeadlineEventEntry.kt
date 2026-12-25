package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.orNull
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.Candidate
import com.typewritermc.events.DeadlineContext
import com.typewritermc.events.DeadlineLinks
import com.typewritermc.events.DeadlineScope
import com.typewritermc.events.DeadlineSubscriber
import com.typewritermc.events.Rule
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.time.Instant

/**
 * Runs its changes on the realm once the [deadline] a value of [variable] says has passed, also while no server runs. A
 * write that moves the deadline postpones it, and one that takes it away cancels it. Afterwards it starts its links for
 * whoever is there to see them.
 */
@TypewriterType(id = "b86d2c0f4a7e4915a3d8e6f1709b5c24")
@TypewriterDisplay(name = "Deadline Event", description = "Finishes something later, when a variable says so.", icon = "mdi:timer-check")
data class DeadlineEventEntry<T>(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val variable: Ref<DeadlineLinks.Subscriber, StoredVariable>,
    override val deadline: Var<Instant?, DeadlineScope<T>> = Var.Value(null),
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
    override val changes: Var<Changes, DeadlineContext<T>> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Linking,
    DeadlineSubscriber<T>

/** An event's value type is the one its variable holds, so `value` reads as that. */
@TypewriterDynamicProvider
object DeadlineEventDynamic : DynamicProvider {
    override fun Dynamics.register() {
        bind(DeadlineEventEntryBind.T) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            answer(variable.typeArgument(1))
        }
    }
}

/** The realm ran the entry [subscription] because a deadline of its variable passed, as [player] sees it. */
@TypewriterType(id = "0e5b7c93d1f84a62b7a4c8d20f69e135")
data class DeadlinePassed<S : Any>(
    override val subscription: S,
    val player: Protagonist,
    /** Why the realm refused the changes, or null when it made them. */
    val refused: String? = null,
) : SubscribedEvent<S>

@Rule
suspend fun DeadlinePassed<DeadlineEventEntry<*>>.start(entry: Candidate<DeadlineEventEntry<*>>) {
    entry.follow(refused?.let(::Refused) ?: Committed)
}
