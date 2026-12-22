package com.typewritermc.engine.pages

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.root
import com.typewritermc.events.StoredVariable
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.Settable
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.type_catalog.ValuePath

/** K identifies the owners of one value. A missing row reads the published default. */
@TypewriterType(id = "9665a727f0f4455095f437d21c15ce7f")
data class Variable<K, T>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String,
    val default: Var<T, DefinitionScope>,
    /** What every value written here must meet, whoever writes it. */
    val requirements: List<Requirement<T>> = emptyList(),
) : StaticEntry,
    StoredVariable

@TypewriterDynamicProvider
object VariableDynamic : DynamicProvider {
    override fun Dynamics.register() {
        each(VariableDefinition.id) { stored(VariableFields.default, VariableFields.requirements) }
    }
}

/** One creator variable and the keys identifying this particular stored value. */
data class VariableValue<K, T : Any>(
    val variable: ResourceIdentity<Variable<K, T>>,
    val key: K,
    val value: T,
)

@OptIn(GeneratedSdkApi::class)
fun <K, T : Any> variableValue(
    variable: ResourceIdentity<Variable<K, T>>,
    key: K,
): Settable<T> {
    val keys =
        when (key) {
            Unit -> {
                emptyMap()
            }

            is Identity -> {
                val role = requireNotNull(key::class.simpleName).replaceFirstChar { it.lowercase() }
                mapOf(role to Owner.One(key))
            }

            is Set<*> -> {
                mapOf("set" to Owner.Group(key.mapTo(linkedSetOf()) { it as Identity }))
            }

            else -> {
                error("A variable needs an identity, a set of identities or Unit")
            }
        }
    val declaration = Declaration.Content(variable.resource, VariableFields.default.path)
    val place = Place(declaration, keys, ValuePath.root)
    return Settable(place) { keys }
}
