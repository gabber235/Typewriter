package com.typewritermc.formula.check

import com.typewritermc.types.ResourceId

/**
 * The fields this formula reads of the values it is given as [names], or null when it uses one of those whole, or none of
 * them at all. A name bound again inside the formula counts too, so this never misses a field.
 */
fun CheckedFormula.fieldsRead(names: Set<String>): Set<String>? {
    val fields = linkedSetOf<String>()

    fun follows(node: CheckedExpression): Boolean = node is LocalRead && node.name in names

    fun usesWhole(node: CheckedExpression): Boolean =
        when {
            node is ThingRead && follows(node.target) -> {
                if (!node.isKey) fields += node.name
                false
            }

            node is FieldRead && follows(node.target) -> {
                fields += node.field
                false
            }

            else -> {
                follows(node) || node.parts.any(::usesWhole)
            }
        }
    return fields.takeUnless { usesWhole(tree) || fields.isEmpty() }
}

/** What changes write of [variable]: these [fields] of a thing, or null for its whole value. */
data class Written(
    val variable: ResourceId,
    val fields: Set<String>?,
)

/**
 * Everything these changes can store, on any branch. What they drop is not among it, because data that goes away with its
 * thing is no change.
 */
fun CheckedFormula.written(): Set<Written> = buildSet { tree.collectWritten(this) }

private fun CheckedExpression.collectWritten(into: MutableSet<Written>) {
    if (this is Assign) into += Written(variable, (target as? ThingRead)?.let { setOf(it.name) })
    if (this is Make) into += Written(variable, fields.keys)
    parts.forEach { it.collectWritten(into) }
}
