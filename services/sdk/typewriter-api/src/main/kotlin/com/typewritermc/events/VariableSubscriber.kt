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

/** An entry holding a stored value that formulas read and changes write. */
interface StoredVariable : Entry

/**
 * An entry the realm runs once for every change of [variable], which holds a [T], whether or not a player is there to
 * see it.
 */
interface VariableSubscriber<T> : Entry {
    val variable: Ref<VariableLinks.Subscriber, StoredVariable>
    val condition: Var<Boolean, VariableContext<T>>
    val changes: Var<Changes, VariableContext<T>>
}

@ReferenceContract("63592f04f6184bdc9096491419ce4242")
interface VariableLinksContract {
    interface Subscriber : Many<VariableSubscriber<*>>

    interface Target : One<StoredVariable>
}

/** What a creator starts from when adding an entry that follows a variable. */
object VariableSubscriberAuthoring : Authoring {
    val subscriber =
        VariableSubscriberDefinition.rules {
            condition { initialize { true } }
            changes { initialize { Changes.NONE } }
        }
}
