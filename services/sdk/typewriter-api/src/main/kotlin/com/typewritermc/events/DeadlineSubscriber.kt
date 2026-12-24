package com.typewritermc.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.formula.Var
import com.typewritermc.stored.Changes
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import kotlin.time.Instant

/** What a deadline is read from: the value a write left. It reads nothing else, so it moves only when that value does. */
interface DeadlineScope<T> {
    val value: T
}

/**
 * An entry the realm runs once when the moment its [variable] waits for has passed, whether or not a player is there to
 * see it. Each stored value waits for the [deadline] it says itself, and for nothing when that is null.
 */
interface DeadlineSubscriber<T> : Entry {
    val variable: Ref<DeadlineLinks.Subscriber, StoredVariable>
    val deadline: Var<Instant?, DeadlineScope<T>>
    val changes: Var<Changes, DeadlineContext<T>>
}

@ReferenceContract("7d0f6a4be2c94d5f8b1e3c5a92f7604d")
interface DeadlineLinksContract {
    interface Subscriber : Many<DeadlineSubscriber<*>>

    interface Target : One<StoredVariable>
}

/** What a creator starts from when adding an entry that waits for a moment in a variable. */
object DeadlineSubscriberAuthoring : Authoring {
    val subscriber = DeadlineSubscriberDefinition.rules { changes { initialize { Changes.NONE } } }
}
