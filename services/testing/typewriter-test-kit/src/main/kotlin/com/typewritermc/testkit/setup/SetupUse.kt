package com.typewritermc.testkit.setup

import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.formula.definitionVar
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.typed_value.PortableValue

/** What one use of a book gives it, written under the id of each Definition and outlet, which is how a use stores them. */
class SetupUse internal constructor(
    private val given: List<SetupGiven>,
) : SetupStored {
    override fun placeholder(stored: DataValue): Any {
        val written = (stored as DataValue.NamedWrapper).value
        return PortableValue(actualType = written.actualType.use, payload = written.payload)
    }

    override fun stored(
        owner: ResourceId,
        encode: (TypeUse, Any) -> DataValue,
    ): DataValue {
        val fields = given.map { it.id.value to encode(it.type, it.value) }
        return DataValue.named(TypeDefinitionId.derived(owner.toSkir(), "T").namedUse(), DataValue.record(*fields.toTypedArray()))
    }
}

/** What a use gives [id], a value or links of [type]. */
class SetupGiven internal constructor(
    internal val id: ResourceId,
    internal val type: TypeUse,
    internal val value: Any,
)

/** What a use of a book fills in and connects. */
fun useOf(vararg given: SetupGiven): SetupUse = SetupUse(given.asList())

/** [value] for the Definition [id] of the book, which holds a [type]. */
fun filled(
    id: ResourceId,
    type: TypeUse,
    value: Var<*, DefinitionScope>,
): SetupGiven = SetupGiven(id, definitionVar(type), value)

/** What hangs behind the outlet [id] of the book, whose field is of [type]. */
fun connected(
    id: ResourceId,
    type: TypeUse,
    value: Any,
): SetupGiven = SetupGiven(id, type, value)
