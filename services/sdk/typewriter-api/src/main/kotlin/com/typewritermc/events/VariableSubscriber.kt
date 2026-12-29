package com.typewritermc.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.stored.Changes
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract

/** What a stored row, a requirement and an event call the one value a variable keeps. */
const val KEPT_VALUE: String = "value"

/** What a requirement and an event call the value there was before. */
const val PREVIOUS_VALUE: String = "previous"

/** The type the content of a variable of one value gives beside its type parameters: a record of its keys and its [KEPT_VALUE]. */
const val VARIABLE_ROW: String = "Row"

/** Beside that, a record of what an event about a change of the variable gives: its keys, the [KEPT_VALUE] and the [PREVIOUS_VALUE]. */
const val VARIABLE_CHANGE: String = "Change"

/** And one of what an event about a moment in it gives: its keys and the [KEPT_VALUE]. */
const val VARIABLE_MOMENT: String = "Moment"

/** An entry holding stored values that formulas read and changes write, one for each set of its [keys]. */
interface StoredVariable : Entry {
    /** What says which value is meant, in the order a call gives them. Without any, everyone shares one. */
    val keys: List<Parameter>
}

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
