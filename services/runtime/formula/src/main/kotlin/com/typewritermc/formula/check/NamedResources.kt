package com.typewritermc.formula.check

import com.typewritermc.types.ResourceId

/** A resource a formula names. [field] is the one field it reads right there, or null where it uses the resource itself. */
data class NamedResource(
    val id: ResourceId,
    val field: String?,
)

/** Every resource this expression names, wherever in it, each with what it uses of it. */
fun CheckedExpression.namedResources(): Set<NamedResource> = buildSet { collectNamed(this@namedResources) }

private fun MutableSet<NamedResource>.collectNamed(from: CheckedExpression) {
    val named = (from as? FieldRead)?.target as? ResourceRead
    when {
        named != null -> add(NamedResource(named.id, from.field))
        from is ResourceRead -> add(NamedResource(from.id, null))
        from is EveryRow -> add(NamedResource(from.variable, null))
    }
    (named ?: from).parts.forEach { collectNamed(it) }
}
