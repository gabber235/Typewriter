package com.typewritermc.formula.chain

import com.typewritermc.formula.FilledInput
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.Parameter
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeUse

/** One [Parameter] as its list holds it. What is stored knows it by [id], which stays when it is renamed or moved. */
data class ListedParameter(
    val id: String,
    val name: String,
    val type: TypeUse,
)

/** The items of this list of [Parameter] that are complete. One without a name or a type does not ask for anything yet. */
fun DataValue?.parameters(): List<ListedParameter> =
    (this?.unwrapNamed() as? DataValue.ListValueWrapper)
        ?.value
        ?.items
        .orEmpty()
        .mapNotNull { item ->
            val fields = fieldsOf(item.value)
            val name = (fields.valueOf(Parameter::name.name) as? DataValue.StringValueWrapper)?.value?.takeIf { it.isNotBlank() }
            val type = (fields.valueOf(Parameter::type.name) as? DataValue.TypeUseWrapper)?.value
            if (name == null || type == null) null else ListedParameter(item.id.value, name, type)
        }

/** The inputs this list of [Parameter] asks every link for. */
fun DataValue?.askedInputs(): Set<DeclaredOutput> = parameters().mapTo(linkedSetOf()) { DeclaredOutput(it.name, it.type, input = it.id) }

/** One value a link fills in: for which [input], as a [type], and the [item] of the list of [field] it is in the link. */
data class FilledIn(
    val input: String,
    val type: TypeUse,
    val field: String,
    val item: ItemId,
)

/** What this link fills in for the inputs of the entry it leads to. */
fun DataValue.filledIn(): List<FilledIn> =
    fieldsOf(this).flatMap { field -> field.value.filled().map { FilledIn(it.input, it.type, field.name, it.item) } }

/** One value a list of [FilledInput] holds: for which [input], as a [type], and which [item] of the list it is. */
data class FilledValue(
    val input: String,
    val type: TypeUse,
    val item: ItemId,
)

/** What this list of [FilledInput] fills in, without the items that are not finished. */
fun DataValue.filled(): List<FilledValue> =
    (unwrapNamed() as? DataValue.ListValueWrapper)?.value?.items.orEmpty().mapNotNull { item ->
        val filled = (item.value as? DataValue.NamedWrapper)?.value ?: return@mapNotNull null
        val type =
            filled.actualType
                .takeIf { it.definition == InputValueDefinition.id }
                ?.arguments
                ?.singleOrNull()
        val input = (fieldsOf(filled.payload).valueOf(FilledInput::input.name) as? DataValue.StringValueWrapper)?.value
        if (type == null || input == null) null else FilledValue(input, type, item.id)
    }

private fun fieldsOf(value: DataValue): Collection<FieldValue> = (value.unwrapNamed() as? DataValue.RecordWrapper)?.value?.fields.orEmpty()

private fun Collection<FieldValue>.valueOf(name: String): DataValue? = firstOrNull { it.name == name }?.value
