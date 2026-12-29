package com.typewritermc.formula.syntax

/** This and everything written in it, also what may not run. */
internal fun Expression.everyPart(): Sequence<Expression> = sequenceOf(this) + within().asSequence().flatMap { it.everyPart() }

private fun Expression.within(): List<Expression> =
    when (this) {
        is Block -> {
            lines.flatMap { it.values() }
        }

        is If -> {
            listOfNotNull(condition.value(), then, otherwise)
        }

        is When -> {
            listOfNotNull(subject?.value()) +
                arms.flatMap { arm -> arm.patterns.mapNotNull { it.value() } + listOfNotNull(arm.guard, arm.body) }
        }

        is Lambda -> {
            listOf(body)
        }

        is Binary -> {
            listOf(left, right)
        }

        else -> {
            parts()
        }
    }

private fun Line.values(): List<Expression> =
    when (this) {
        is Expression -> listOf(this)
        is Let -> listOfNotNull(value, otherwise)
        is LocalFunction -> listOf(body)
    }

private fun WhenPattern.value(): Expression? =
    when (this) {
        is WhenPattern.In -> value
        is WhenPattern.Value -> value
        is WhenPattern.Is, is WhenPattern.Else -> null
    }

internal fun Condition.value(): Expression =
    when (this) {
        is LetCondition -> value
        is Expression -> this
    }

/** What of this always runs with it, in that order. */
internal fun Expression.parts(): List<Expression> =
    when (this) {
        is Call -> listOf(callee) + arguments.map { it.value } + listOfNotNull(trailing)
        is Member -> listOf(target)
        is Index -> listOf(target, index)
        is Assignment -> listOf(target, value)
        is Unary -> listOf(value)
        is TypeTest -> listOf(value)
        is SafeCast -> listOf(value)
        else -> listed()
    }

/** What of this always runs with it, for one that is written as a list of any length. */
private fun Expression.listed(): List<Expression> =
    when (this) {
        is ChainedComparison -> listOf(first) + rest.map { it.second }
        is StringTemplate -> parts.filterIsInstance<TemplatePart.Hole>().map { it.value }
        is ListLiteral -> items
        is MapLiteral -> entries.flatMap { listOf(it.first, it.second) }
        else -> emptyList()
    }
