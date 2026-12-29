package com.typewritermc.engine.overrides

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.authoring.orNull
import com.typewritermc.engine.audiences.AudienceChild
import com.typewritermc.engine.pages.ManifestPage
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.OverrideContext
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.VariableOverride
import com.typewritermc.events.VariableOverrides
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.FilledInput
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.formula.heldFieldType
import com.typewritermc.library.PageElements
import com.typewritermc.live.DecidesLive
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.ValueLocation

/**
 * Makes [variable] read as [result] while [during] holds and the book applies to its player, who is the key called
 * `protagonist`. Without one there is nobody to ask. Several in force at once each change what the one of a lower priority
 * made of it. Under an audience it only counts for who is inside.
 */
@TypewriterType(id = "2172fef332ee4826b389d748aff00c39")
@TypewriterDisplay(
    name = "Override",
    description = "Makes a variable read as something else for a while. What is saved stays as it is.",
    icon = "mdi:layers",
    color = "#00897B",
)
data class OverrideEntry<T>(
    override val page: Ref<PageElements.Element, ManifestPage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val variable: Ref<VariableOverrides.Override, StoredVariable>,
    override val field: String = "",
    override val keys: List<FilledInput> = emptyList(),
    override val during: Var<Boolean, InteractionContext>,
    override val result: Var<T, OverrideContext<T>>,
) : AudienceChild,
    VariableOverride<T>,
    DecidesLive

/** An override gives what its variable holds, or what the one field it changes does. */
@TypewriterDynamicProvider
object OverrideDynamic : DynamicProvider {
    override fun Dynamics.register() {
        bind(OverrideEntryBind.T) { entry ->
            val variable = entry.variable.orNull() ?: return@bind
            val field = entry.field.orNull().orEmpty()
            val holds = ValueLocation.of(variable.target.toSkir()).append(VariableFields.holds.path)
            answer(if (field.isEmpty()) variable.typeArgument(1) else heldFieldType(holds, field) ?: return@bind)
        }
    }
}
