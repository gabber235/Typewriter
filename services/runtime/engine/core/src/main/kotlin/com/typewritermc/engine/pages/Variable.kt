package com.typewritermc.engine.pages

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.orNull
import com.typewritermc.authoring.root
import com.typewritermc.events.StoredVariable
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.KeyValue
import com.typewritermc.stored.ONLY_KEY
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.Settable
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValuePath

/**
 * A value that is stored while the server runs, one for each set of its [keys]. A missing row reads the published
 * [default]. `K` follows from the list, so nobody chooses it: Unit without keys, the type of the only key, or a record of
 * several by name.
 */
@TypewriterType(id = "9665a727f0f4455095f437d21c15ce7f")
data class Variable<K, T>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String,
    override val keys: List<Parameter> = emptyList(),
    val default: Var<T, DefinitionScope>,
    /** What every value written here must meet, whoever writes it. */
    val requirements: List<Requirement<T>> = emptyList(),
) : StaticEntry,
    StoredVariable

@TypewriterDynamicProvider
object VariableDynamic : DynamicProvider {
    override fun Dynamics.register() {
        each(VariableDefinition.id) { stored(VariableFields.default, VariableFields.requirements, VariableFields.keys) }
        bind(VariableBind.K) { variable ->
            val keys = variable.keys.orNull() ?: return@bind
            val named =
                keys.items().orNull().orEmpty().map { id ->
                    val key = keys.item(id).orNull() ?: return@bind
                    (key.name.orNull() ?: return@bind) to (key.type.orNull() ?: return@bind).use
                }
            // Names that cannot be told apart are a finding at the key, and make no record.
            if (named.size > 1 && (named.any { it.first.isBlank() } || named.distinctBy { it.first }.size < named.size)) return@bind
            when (named.size) {
                0 -> answer(ScalarKind.UNIT.use)
                1 -> answer(named.single().second)
                else -> named.forEach { (name, type) -> field(name, type) }
            }
        }
    }
}

/** One creator variable and the keys identifying this particular stored value. */
data class VariableValue<K, T : Any>(
    val variable: ResourceIdentity<Variable<K, T>>,
    val key: K,
    val value: T,
)

/**
 * What [variable] keeps for [key], which is Unit when it has no keys and the only key when it has one. Which key is which
 * of several is in the content alone, so only formulas read a variable like that.
 */
@OptIn(GeneratedSdkApi::class)
fun <K, T : Any> variableValue(
    variable: ResourceIdentity<Variable<K, T>>,
    key: K,
): Settable<T> {
    val keys = if (key == Unit) emptyMap() else mapOf(ONLY_KEY to variableKey(key))
    val place = Place(Declaration.Content(variable.resource, VariableFields.default.path), keys, ValuePath.root)
    return Settable(place) { keys }
}

private fun variableKey(key: Any?): KeyValue =
    when (key) {
        is String -> KeyValue.Plain(DataValue.StringValueWrapper(key))
        else -> Owner.of(key)
    }
