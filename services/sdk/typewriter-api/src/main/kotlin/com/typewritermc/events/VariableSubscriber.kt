package com.typewritermc.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.formula.Var
import com.typewritermc.library.Shareable
import com.typewritermc.stored.Changes
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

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
interface StoredVariable :
    Shareable,
    Overridable {
    override val name: String
}

/**
 * An entry the realm runs once for every change of [variable], which holds a [T], whether or not a player is there to
 * see it. [runsWhen] says what counts as one.
 */
interface VariableSubscriber<T> : Entry {
    val variable: Ref<VariableLinks.Subscriber, StoredVariable>
    val runsWhen: RunsWhen
    val condition: Var<Boolean, VariableContext<T>>
    val changes: Var<Changes, VariableContext<T>>
}

/**
 * What starts an entry that follows a variable. Its `value` and `previous` are what the variable reads as with its overrides,
 * except for one that runs when it is [Saved].
 */
@TypewriterType(id = "1e30d356ff0e42debb8cd4616c8677c7")
sealed interface RunsWhen {
    /** The variable reads as something else, because of a save or of an override. A save an override hides is no change. */
    @TypewriterDisplay(
        name = "It reads differently",
        description = "A save or an override changes the value formulas see.",
        icon = "mdi:swap-horizontal",
    )
    data object ReadsDifferently : RunsWhen

    /** A change is saved, whatever the overrides make of it. */
    @TypewriterDisplay(
        name = "A save changes it",
        description = "Reacts to a change in the saved value even if an override hides it.",
        icon = "mdi:content-save-outline",
    )
    data object Saved : RunsWhen

    /** [override] starts to be in force, or without one the first of any does. */
    @TypewriterDisplay(
        name = "An override begins",
        description = "Choose an override to watch. Leave it empty to react when the first override starts.",
        icon = "mdi:layers-plus",
    )
    data class OverrideBegins(
        val override: Ref<ChosenOverrides.Event, VariableOverride<*>>? = null,
    ) : RunsWhen

    /** [override] is in force no longer, or without one the last of any is not. */
    @TypewriterDisplay(
        name = "An override ends",
        description = "Choose an override to watch. Leave it empty to react when the last override ends.",
        icon = "mdi:layers-remove",
    )
    data class OverrideEnds(
        val override: Ref<ChosenOverrides.Event, VariableOverride<*>>? = null,
    ) : RunsWhen
}

/** The override an event waits for to begin or to end. */
@ReferenceContract("8a72054315c94d66b0090e918d9c615b")
interface ChosenOverridesContract {
    interface Event : Many<VariableSubscriber<*>>

    interface Override : Many<VariableOverride<*>>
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
            runsWhen { initialize { RunsWhen.ReadsDifferently } }
            condition { initialize { true } }
            changes { initialize { Changes.NONE } }
        }
}
