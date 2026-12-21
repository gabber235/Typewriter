package com.typewritermc.engine.pages

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType

/** K identifies the owners of one value. A missing row reads the published default. */
@TypewriterType(id = "9665a727f0f4455095f437d21c15ce7f")
data class Variable<K, T>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String,
    val default: Var<T, DefinitionScope>,
) : StaticEntry

@TypewriterDynamicProvider
object VariableDynamic : DynamicProvider {
    override fun Dynamics.register() {
        each(VariableDefinition.id) { stored(VariableFields.default) }
    }
}
