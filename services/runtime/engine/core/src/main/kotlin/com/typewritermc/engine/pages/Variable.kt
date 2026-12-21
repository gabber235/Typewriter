package com.typewritermc.engine.pages

import com.typewritermc.authoring.root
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

/** One creator variable and the keys identifying this particular stored value. */
data class VariableValue<K, T : Any>(
    val variable: com.typewritermc.identity.ResourceIdentity<Variable<K, T>>,
    val key: K,
    val value: T,
)

@OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)
fun <K, T : Any> variableValue(
    variable: com.typewritermc.identity.ResourceIdentity<Variable<K, T>>,
    key: K,
): com.typewritermc.stored.Settable<T> {
    val keys = when (key) {
        Unit -> emptyMap()
        is com.typewritermc.identity.Identity -> {
            val role = requireNotNull(key::class.simpleName).replaceFirstChar { it.lowercase() }
            mapOf(role to com.typewritermc.stored.Owner.One(key))
        }
        is Set<*> -> mapOf("set" to com.typewritermc.stored.Owner.Group(key.mapTo(linkedSetOf()) { it as com.typewritermc.identity.Identity }))
        else -> error("A variable needs an identity, a set of identities or Unit")
    }
    val declaration = com.typewritermc.stored.Declaration.Content(variable.resource, VariableFields.default.path)
    val place = com.typewritermc.stored.Place(declaration, keys, skirout.editor.v1.type_catalog.ValuePath.root)
    return com.typewritermc.stored.Settable(place) { keys }
}
