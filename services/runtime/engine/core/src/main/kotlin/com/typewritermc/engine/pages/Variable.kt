package com.typewritermc.engine.pages

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.bind
import com.typewritermc.authoring.orNull
import com.typewritermc.authoring.root
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.PREVIOUS_VALUE
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.VARIABLE_CHANGE
import com.typewritermc.events.VARIABLE_MOMENT
import com.typewritermc.events.VARIABLE_ROW
import com.typewritermc.formula.BindBuilder
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Holds
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.books.usedBookType
import com.typewritermc.formula.execution.fieldsType
import com.typewritermc.formula.execution.thingType
import com.typewritermc.formula.heldFields
import com.typewritermc.formula.isThing
import com.typewritermc.formula.valueType
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookFields
import com.typewritermc.library.PageElements
import com.typewritermc.library.PageFields
import com.typewritermc.library.nameOfUse
import com.typewritermc.library.reusable
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.KeyValue
import com.typewritermc.stored.ONLY_KEY
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.Settable
import com.typewritermc.stored.keysOfUse
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValuePath

/**
 * What is stored while the server runs, one for each set of its [keys]. [holds] says what that is: one value, or the fields
 * of a thing. Both types follow from the content, so nobody chooses them. `K` is Unit without keys, the type of the only
 * key, or a record of several by name. `T` is the type of the one value, or a record of every field by name. The keys of a
 * thing are always a record, which tells the things of this variable from those of another.
 */
@TypewriterType(id = "9665a727f0f4455095f437d21c15ce7f")
data class Variable<K, T>(
    override val page: Ref<PageElements.Element, StaticPage>,
    override val placement: GraphPlacement,
    override val name: String,
    override val keys: List<Parameter> = emptyList(),
    override val holds: Holds,
    /** What every value written here must meet, whoever writes it. */
    val requirements: List<Requirement<T>> = emptyList(),
) : StaticEntry,
    StoredVariable

@TypewriterDynamicProvider
object VariableDynamic : DynamicProvider {
    override fun Dynamics.register() {
        each(VariableDefinition.id) { stored(VariableFields.holds, VariableFields.requirements, VariableFields.keys) }
        bind(VariableBind.K) { bindKeys(it) }
        bind(VariableBind.T) { bindValue(it) }
        bind(VariableBind.T.beside(VARIABLE_ROW)) { bindRow(it) }
        bind(VariableBind.T.beside(VARIABLE_CHANGE)) { bindFollowed(it, hasPrevious = true) }
        bind(VariableBind.T.beside(VARIABLE_MOMENT)) { bindFollowed(it, hasPrevious = false) }
    }

    private fun BindBuilder.bindKeys(variable: VariableDraft<*, *>) {
        val keys = namedKeys(variable) ?: return
        val holds = variable.holds.orNull() ?: return
        when {
            holds.isThing || keys.size > 1 -> record(keys)
            keys.isEmpty() -> answer(ScalarKind.UNIT.use)
            else -> answer(keys.single().second)
        }
    }

    /** The name and type of each key, or null while one of them is not finished. */
    private fun BindBuilder.namedKeys(variable: VariableDraft<*, *>): List<Pair<String, TypeUse>>? {
        val keys = variable.keys.orNull() ?: return null
        return keys.items().orNull().orEmpty().map { id ->
            val key = keys.item(id).orNull() ?: return null
            (key.name.orNull() ?: return null) to (key.type.orNull() ?: return null).use
        }
    }

    private fun BindBuilder.bindValue(variable: VariableDraft<*, *>) {
        val holds = variable.holds.orNull() ?: return
        holds.valueType()?.let { return answer(it) }
        record(holds.heldFields())
    }

    /** A thing is a row by itself, so a variable of those needs no record of one. */
    private fun BindBuilder.bindRow(variable: VariableDraft<*, *>) {
        val keys = namedKeys(variable) ?: return
        val value = variable.holds.orNull()?.valueType() ?: return
        record(keys + (KEPT_VALUE to value))
    }

    /** What an event about the variable gives: its keys and its value, which is the thing itself when that holds fields. */
    private fun BindBuilder.bindFollowed(
        variable: VariableDraft<*, *>,
        hasPrevious: Boolean,
    ) {
        val keys = namedKeys(variable) ?: return
        val holds = variable.holds.orNull() ?: return
        val resource = variable.location.resource
        val value = holds.valueType()
        val kept = keys + (KEPT_VALUE to (value ?: thingType(resource)))
        val given = kept + listOfNotNull(use(variable)?.takeIf { (name, _) -> kept.none { it.first == name } })
        record(if (hasPrevious) given + (PREVIOUS_VALUE to (value ?: fieldsType(resource))) else given)
    }

    /** Which use of its book the variable is of, by the name and type an event has it, or null when that is no reusable book. */
    private fun BindBuilder.use(variable: VariableDraft<*, *>): Pair<String, TypeUse>? {
        val page = variable.page.orNull()?.target ?: return null
        val book = read(PageFields.book.bind(page)).orNull()?.target ?: return null
        if (binding(BookFields.reuse.bind(book)).orNull()?.reusable() == null) return null
        val title = read(BookFields.title.bind(book)).orNull()?.takeIf { it.isNotBlank() } ?: return null
        return nameOfUse(title) to usedBookType(book.toSkir())
    }

    /** Names that cannot be told apart are a finding where they are written, and make no record. */
    private fun BindBuilder.record(fields: List<Pair<String, TypeUse>>) {
        if (fields.areTold()) fields.forEach { (name, type) -> field(name, type) }
    }

    /** Whether every one of these has a name of its own. */
    private fun List<Pair<String, TypeUse>>.areTold(): Boolean =
        none { (name, _) -> name.isBlank() } && distinctBy { (name, _) -> name }.size == size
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
    val own = if (key == Unit) emptyMap() else mapOf(ONLY_KEY to variableKey(key))
    val keys = own + keysOfUse(variable.path)
    val place = Place(Declaration.Content(variable.resource, VariableFields.holds.path), keys, ValuePath.root)
    return Settable(place) { keys }
}

private fun variableKey(key: Any?): KeyValue =
    when (key) {
        is String -> KeyValue.Plain(DataValue.StringValueWrapper(key))
        else -> Owner.of(key)
    }
