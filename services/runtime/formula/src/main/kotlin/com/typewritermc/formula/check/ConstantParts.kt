package com.typewritermc.formula.check

/**
 * The largest parts of this tree that build a value and read nothing, such as `Date(2026, 12, 24)`. Each always gives
 * the same answer, so it can be asked on its own wherever the formula stands, also where the whole one cannot run yet.
 */
fun CheckedExpression.constantParts(): List<CheckedExpression> =
    buildList {
        if (collect(this)) add(this@constantParts)
    }.filter { it.builds() }

/** Whether this reads nothing. Otherwise the constant parts directly below it are the largest, and join [found]. */
private fun CheckedExpression.collect(found: MutableList<CheckedExpression>): Boolean {
    val constant = parts.filter { it.collect(found) }
    if (constant.size == parts.size && canBeConstant) return true
    found += constant
    return false
}

/** Whether this reads nothing when no part of it does. */
internal val CheckedExpression.canBeConstant: Boolean
    get() =
        this is Constant || this is KeyLiteral || this is Construct || this is ListOf || this is MapOf ||
            (this is FunctionCall && !function.readsTime && !function.rolls && function.live == null && !function.reported)

private fun CheckedExpression.builds(): Boolean = this is Construct || parts.any { it.builds() }
