package com.typewritermc.formula

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.orNull
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation

/** What a variable holds for each set of its keys. */
@TypewriterType(id = "5a0c7d0f7c0b4d7c9e0e6b0c1b8f4a21")
abstract class Holds

/** One value. Naming the variable gives that value, which is [default] until something is stored. */
@TypewriterType(id = "b3a1c2be0f5d4a0c8a55f6f2d6c7e913")
data class OneValue<T>(
    val default: Var<T, DefinitionScope>,
) : Holds()

/**
 * Fields that are read and changed one at a time. Naming the variable gives the thing they belong to, and that name is
 * also a type. Without any, the thing only exists.
 */
@TypewriterType(id = "e1f0a7c4d2b34f6f8f0d9c3b7a6e5d42")
data class Fields(
    val fields: List<HeldField> = emptyList(),
) : Holds()

/** One field of a thing. What is stored remembers a field by its place in the list, so a creator can rename it. */
@TypewriterType(id = "0d9e4b6a3c7f45d1a2b8e7f6c5d40e13")
abstract class HeldField {
    abstract val name: String
}

/** A field of type [T], which reads [default] until something is stored in it. */
@TypewriterType(id = "7c2f9b1e8d3a4e6b9f0a1c5d7e8b2f64")
data class FieldOf<T>(
    override val name: String,
    val default: Var<T, DefinitionScope>,
) : HeldField()

/** The type of the one value this holds, or null when it holds fields or its creator did not say yet. */
fun HoldsDraft.valueType(): TypeUse? =
    actualType
        .orNull()
        ?.takeIf { it.definition == OneValueDefinition.id }
        ?.arguments
        ?.singleOrNull()

/** Whether this holds the fields of a thing. */
val HoldsDraft.isThing: Boolean get() = actualType.orNull()?.definition == FieldsDefinition.id

/** The name and type of each field this holds, without those a creator did not finish. */
context(reads: AuthoredReads)
fun HoldsDraft.heldFields(): List<Pair<String, TypeUse>> {
    if (!isThing) return emptyList()
    val fields = FieldsDraft(binding).fields.orNull() ?: return emptyList()
    return fields.items().orNull().orEmpty().mapNotNull { id ->
        val field = fields.item(id).orNull() ?: return@mapNotNull null
        val name = field.name.orNull()?.takeIf { it.isNotBlank() }
        val type =
            field.actualType
                .orNull()
                ?.arguments
                ?.singleOrNull()
        if (name == null || type == null) null else name to type
    }
}

/** The type of the one value held [at] a place, or null while it holds fields or its creator did not say yet. */
@OptIn(GeneratedSdkApi::class)
context(reads: AuthoredReads)
fun heldValueType(at: ValueLocation): TypeUse? =
    reads
        .binding(boundPath<HoldsDraft>(at, HoldsDefinition.id.use()))
        .orNull()
        ?.let(::HoldsDraft)
        ?.valueType()

/** The type of the field whose item in the list is [id] of what is held [at] a place, or null while that has no such field. */
@OptIn(GeneratedSdkApi::class)
context(reads: AuthoredReads)
fun heldFieldType(
    at: ValueLocation,
    id: String,
): TypeUse? {
    val holds = reads.binding(boundPath<HoldsDraft>(at, HoldsDefinition.id.use())).orNull()?.let(::HoldsDraft)
    if (holds?.isThing != true) return null
    val field =
        FieldsDraft(holds.binding)
            .fields
            .orNull()
            ?.item(ItemId(value = id))
            ?.orNull() ?: return null
    return field.actualType
        .orNull()
        ?.arguments
        ?.singleOrNull()
}
