package com.typewritermc.formula

import com.typewritermc.types.qualified
import skirout.editor.v1.type_catalog.TypeDefinitionId

/**
 * The bound a formula function's `T : Comparable<T>` becomes. It is no catalog type, so no value has it and no creator
 * can name it: the checker accepts a scalar that formulas can compare with `<`, whose Kotlin value is Comparable too.
 */
object Ordered {
    val id: TypeDefinitionId = TypeDefinitionId.qualified("formula", "Ordered")
}
