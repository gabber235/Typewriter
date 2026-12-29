package com.typewritermc.formula.chain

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
}
