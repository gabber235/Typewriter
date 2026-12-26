package com.typewritermc.realm.edit

import com.typewritermc.authoring.expected
import com.typewritermc.authoring.typedAt
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation

/**
 * How the field [at] of this saved view stores [value], a value a server gave of [type]. Null when the field is gone or
 * takes no value of that type any more. A field that may hold a formula stores it as its plain value, and a formula
 * inside a plain value makes way for it. Whether the value itself is a right one is for the plan of the edit to judge.
 */
internal fun AuthoringView.filled(
    at: ValueLocation,
    type: TypeUse,
    value: DataValue,
): DataValue? {
    val position = resources[at.resource]?.typedAt(at.resource, at.path, catalog.checked) ?: return null
    val held = position.declared.expected

    fun takes(use: TypeUse) = catalog.checked.isReadableAs(type.expected, use.expected)
    val variable = held.named?.takeIf { it.definition == VarDefinition.id }
    return when {
        variable == null || !takes(variable.arguments.first()) -> value.takeIf { !position.computed && takes(held) }

        // The Var around a computed part holds it, so the part itself is only its value.
        position.computed -> value

        else -> DataValue.named(VarValueDefinition.id.namedUse(variable.arguments), DataValue.record("value" to value))
    }
}
