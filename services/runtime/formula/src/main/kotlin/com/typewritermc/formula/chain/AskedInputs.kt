package com.typewritermc.formula.chain

import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.FilledInput
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeUse

/** The inputs this list of [EntryInput] asks for. One without a name or a type is not asked for yet. */
fun DataValue?.askedInputs(): Set<DeclaredOutput> =
    (this?.unwrapNamed() as? DataValue.ListValueWrapper)
        ?.value
        ?.items
        .orEmpty()
        .mapNotNullTo(linkedSetOf()) { item ->
            val fields = fieldsOf(item.value)
            val name = (fields.valueOf(EntryInput::name.name) as? DataValue.StringValueWrapper)?.value?.takeIf { it.isNotBlank() }
            val type = (fields.valueOf(EntryInput::type.name) as? DataValue.TypeUseWrapper)?.value
            if (name == null || type == null) null else DeclaredOutput(name, type, input = item.id.value)
        }

/** One value a link fills in: for which [input], as a [type], and the [item] of the list of [field] it is in the link. */
data class FilledIn(
    val input: String,
    val type: TypeUse,
    val field: String,
    val item: ItemId,
)

/** What this link fills in for the inputs of the entry it leads to. */
fun DataValue.filledIn(): List<FilledIn> =
    fieldsOf(this).flatMap { field ->
        (field.value.unwrapNamed() as? DataValue.ListValueWrapper)?.value?.items.orEmpty().mapNotNull { item ->
            val filled = (item.value as? DataValue.NamedWrapper)?.value ?: return@mapNotNull null
            val type =
                filled.actualType
                    .takeIf { it.definition == InputValueDefinition.id }
                    ?.arguments
                    ?.singleOrNull()
            val input = (fieldsOf(filled.payload).valueOf(FilledInput::input.name) as? DataValue.StringValueWrapper)?.value
            if (type == null || input == null) null else FilledIn(input, type, field.name, item.id)
        }
    }

private fun fieldsOf(value: DataValue): Collection<FieldValue> = (value.unwrapNamed() as? DataValue.RecordWrapper)?.value?.fields.orEmpty()

private fun Collection<FieldValue>.valueOf(name: String): DataValue? = firstOrNull { it.name == name }?.value
