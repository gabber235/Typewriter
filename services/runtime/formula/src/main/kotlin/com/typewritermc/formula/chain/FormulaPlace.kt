package com.typewritermc.formula.chain

import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.ValuePath

/** Where in its entry a formula sits, which decides what of the entry itself it can read. */
sealed interface FormulaPlace {
    /** In changes, which are made once the action is done. */
    data object Changes : FormulaPlace

    /**
     * In the entry's own field [name]. A formula on a link runs when the chain goes on, so it also reads what the links of
     * its field give. Null for a formula in no field.
     */
    data class Field(
        val name: String?,
    ) : FormulaPlace

    /** In what a use of a book hangs behind [outlet]. It runs once a chain comes out there, and reads what the outlet gives. */
    data class Behind(
        val outlet: ResourceId,
    ) : FormulaPlace

    companion object {
        /** Where a formula at [path] of its entry sits, outside of its changes. */
        fun of(path: ValuePath?): FormulaPlace = path?.outlet?.let(::Behind) ?: Field(path?.ownField)
    }
}
