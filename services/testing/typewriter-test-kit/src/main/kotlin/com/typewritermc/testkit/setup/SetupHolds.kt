package com.typewritermc.testkit.setup

import com.typewritermc.events.InteractionContext
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.FieldOf
import com.typewritermc.formula.FieldOfDefinition
import com.typewritermc.formula.Fields
import com.typewritermc.formula.FieldsDefinition
import com.typewritermc.formula.FilledInput
import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.formula.HeldFieldDefinition
import com.typewritermc.formula.Holds
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.OneValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.testkit.CatalogEncoder
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeUse

/** A value of a setup written with the types a creator would have chosen, which a Kotlin value forgets. */
sealed interface SetupChosen {
    val stored: (encode: (TypeUse, Any) -> DataValue) -> DataValue
}

/** What a variable of a setup holds. */
class SetupHolds internal constructor(
    override val stored: (encode: (TypeUse, Any) -> DataValue) -> DataValue,
) : Holds(),
    SetupChosen,
    SetupStored {
    override fun placeholder(stored: DataValue): Any = Fields()

    override fun stored(
        owner: ResourceId,
        encode: (TypeUse, Any) -> DataValue,
    ): DataValue = stored(encode)
}

/** What a part of a setup fills in, which reads as an empty list until the setup is applied. */
class SetupInputs internal constructor(
    override val stored: (encode: (TypeUse, Any) -> DataValue) -> DataValue,
) : List<FilledInput> by emptyList(),
    SetupChosen

/** A field whose content decides the last type argument of the resource that holds it, so only that content can say it. */
interface SetupStored {
    /** A value the Kotlin object can hold in the place of [stored], which is what the field stores. */
    fun placeholder(stored: DataValue): Any

    /** What the field of [owner] stores. */
    fun stored(
        owner: ResourceId,
        encode: (TypeUse, Any) -> DataValue,
    ): DataValue
}

/** What a part stores for [chosen]. */
fun CatalogEncoder.encode(chosen: SetupChosen): DataValue = chosen.stored(::encode)

/** One value of [type] that starts as [default]. */
fun oneValue(
    type: TypeUse,
    default: Var<*, DefinitionScope>,
): SetupHolds = SetupHolds { encode -> encode(OneValueDefinition.id.use(listOf(type)), OneValue(default)) }

/** One field of [type] that starts as [default], which its rows call [id]. */
class SetupField(
    val name: String,
    val type: TypeUse,
    val default: Var<*, DefinitionScope>,
    val id: String = "field-$name",
)

/** The fields of a thing. */
fun fields(vararg fields: SetupField): SetupHolds =
    SetupHolds { encode ->
        val items =
            fields.map { field ->
                val value = encode(FieldOfDefinition.id.use(listOf(field.type)), FieldOf(field.name, field.default))
                ListItem(id = ItemId(value = field.id), value = value)
            }
        val list = DataValue.named(StandardTypes.list.namedUse(listOf(HeldFieldDefinition.id.use())), DataValue.listValue(items))
        DataValue.named(FieldsDefinition.id.namedUse(emptyList()), DataValue.record("fields" to list))
    }

/** One input that is filled in: the id of the input, and a [value] of [type] for it. */
class SetupInput(
    val input: String,
    val type: TypeUse,
    val value: Var<*, InteractionContext>,
)

/** What is filled in for the inputs of an entry, or for the keys an override is about. */
fun inputs(vararg inputs: SetupInput): SetupInputs =
    SetupInputs { encode ->
        val items =
            inputs.map { filled ->
                val value = encode(InputValueDefinition.id.use(listOf(filled.type)), InputValue(filled.input, filled.value))
                ListItem(id = ItemId(value = "line-${filled.input}"), value = value)
            }
        DataValue.named(StandardTypes.list.namedUse(listOf(FilledInputDefinition.id.use())), DataValue.listValue(items))
    }
