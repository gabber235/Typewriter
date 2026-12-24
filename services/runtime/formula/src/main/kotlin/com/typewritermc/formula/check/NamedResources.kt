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
        else -> from.parts().forEach { collectNamed(it) }
    }
}

/** The expressions this one is directly made of. */
private fun CheckedExpression.parts(): List<CheckedExpression> =
    when (this) {
        is FieldRead -> listOf(target)
        is FunctionCall -> arguments.filterNotNull()
        is Invoke -> arguments + function
        is Construct -> fields.values.toList()
        is ListOf -> items
        is MapOf -> entries.flatMap { listOf(it.first, it.second) }
        is Lambda -> listOf(body)
        is Block -> lines.flatMap { it.parts() } + result
        else -> choiceParts()
    }

/** The parts of an expression that decides which of them runs. */
private fun CheckedExpression.choiceParts(): List<CheckedExpression> =
    when (this) {
        is If -> listOf(condition, then, otherwise)
        is When -> listOfNotNull(subject) + arms.flatMap { it.parts() }
        is Logic -> listOf(left, right)
        is Elvis -> listOf(left, right)
        is Guard -> listOfNotNull(condition, message)
        else -> operandParts()
    }

private fun CheckedExpression.operandParts(): List<CheckedExpression> =
    when (this) {
        is Equals -> listOf(left, right)
        is Compare -> listOf(comparison)
        is Not -> listOf(value)
        is TypeTest -> listOf(value)
        is SafeCast -> listOf(value)
        is Assign -> listOf(value)
        is Constant, is LocalRead, is ResourceRead, is FunctionReference, is Invalid -> emptyList()
        else -> error("Every checked node names its parts; ${this::class.simpleName} does not.")
    }

private fun CheckedLine.parts(): List<CheckedExpression> =
    when (this) {
        is LetLine -> listOfNotNull(value, otherwise)
        is FunctionLine -> listOf(function)
        is ExpressionLine -> listOf(value)
    }

private fun WhenArm.parts(): List<CheckedExpression> =
    patterns.filterIsInstance<CheckedPattern.Test>().map { it.condition } + listOfNotNull(guard, body)
