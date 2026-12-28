package com.typewritermc.testkit.setup

import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.FieldOf
import com.typewritermc.formula.FieldOfDefinition
import com.typewritermc.formula.FieldsDefinition
import com.typewritermc.formula.HeldFieldDefinition
import com.typewritermc.formula.Holds
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.OneValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.testkit.CatalogEncoder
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

/** What a variable of a setup holds, written with the types a creator would have chosen, which a Kotlin value forgets. */
class SetupHolds internal constructor(
    internal val stored: (encode: (TypeUse, Any) -> DataValue) -> DataValue,
) : Holds()

/** What a variable stores for [holds]. */
fun CatalogEncoder.encode(holds: SetupHolds): DataValue = holds.stored(::encode)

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
