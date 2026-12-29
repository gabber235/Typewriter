package com.typewritermc.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.formula.FilledInput
import com.typewritermc.formula.Holds
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.Resource
import kotlin.time.Duration

/**
 * What the value of an override reads: the [value] below it, which is the saved one or what an override of a lower priority
 * made of that. The keys of the variable are there too, each by its name.
 */
interface OverrideContext<T> : InteractionContext {
    val value: T
}

/** What an override can change: a variable of a creator, or something the game itself has a value for. It has one for each set of [keys]. */
interface Overridable : Resource {
    val name: String

    /** What says which value is meant, in the order a call gives them. Without any, everyone shares one. */
    val keys: List<Parameter>
    val holds: Holds
}

/**
 * An entry that changes what [variable], which holds a [T], reads as while [during] holds. Nothing is written, so what is
 * saved is back as soon as it no longer holds.
 */
interface VariableOverride<T> : Prioritized {
    val variable: Ref<VariableOverrides.Override, Overridable>

    /** The id of the one field it changes, or empty when the variable holds one value. */
    val field: String

    /** Which keys it is about. A key without a line here means every one. */
    val keys: List<FilledInput>
    val during: Var<Boolean, InteractionContext>

    /** What it reads as, shown to a creator as its value. */
    val result: Var<T, OverrideContext<T>>

    /** How long it goes on after [during] stopped holding. */
    val keepLonger: Duration
}

@ReferenceContract("33061017507f4368baf5cd866a510ee9")
interface VariableOverridesContract {
    interface Override : Many<VariableOverride<*>>

    interface Target : One<Overridable>
}

/** What a creator starts from when adding an entry that overrides a variable. */
object VariableOverrideAuthoring : Authoring {
    val override = VariableOverrideDefinition.rules { during { initialize { true } } }
}
