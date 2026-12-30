package com.typewritermc.formula.check

import com.typewritermc.types.ResourceId

/** A resource a formula names. [field] is the one field it reads right there, or null where it uses the resource itself. */
data class NamedResource(
    val id: ResourceId,
    val field: String?,
    /** Whether [field] is one a variable keeps, which its content names, and not one of the resource. */
    val isKept: Boolean = false,
    /** Which value of a variable it asks for, where it says so. */
    val asked: ReadAs? = null,
)

/** Every resource this expression names, wherever in it, each with what it uses of it. */
fun CheckedExpression.namedResources(): Set<NamedResource> = buildSet { collectNamed(this@namedResources) }

private fun MutableSet<NamedResource>.collectNamed(from: CheckedExpression) {
    val named = (from as? FieldRead)?.target as? ResourceRead
    when {
        named != null -> add(NamedResource(named.id, from.field, asked = named.asked))
        from is ResourceRead -> add(NamedResource(from.id, null, asked = from.asked))
        from is EveryRow -> add(NamedResource(from.variable, null, asked = ReadAs.SAVED))
        from is ThingRead && !from.isKey -> add(NamedResource(from.variable, from.name, isKept = true, asked = from.asked))
    }
    (named ?: from).parts.forEach { collectNamed(it) }
}
