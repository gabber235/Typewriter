package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Binary
import com.typewritermc.formula.syntax.BinaryOperator
import com.typewritermc.formula.syntax.ChainedComparison
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.Literal
import com.typewritermc.formula.syntax.LiteralValue
import com.typewritermc.formula.syntax.Unary
import com.typewritermc.formula.syntax.UnaryOperator
import skirout.editor.v1.type_catalog.TypeUse
import com.typewritermc.formula.syntax.SafeCast as SafeCastNode
import com.typewritermc.formula.syntax.TypeTest as TypeTestNode

// Operators. Arithmetic and comparison are provider functions (`plus`, `compareTo`); `and`, `or`, `not`, `==` and
// `?:` are the language's own.

private val operatorNames: Map<BinaryOperator, String> =
    mapOf(
        BinaryOperator.Plus to "plus",
        BinaryOperator.Minus to "minus",
        BinaryOperator.Times to "times",
        BinaryOperator.Divide to "div",
        BinaryOperator.Remainder to "rem",
        BinaryOperator.Range to "rangeTo",
    )

private val comparisons = setOf(BinaryOperator.Less, BinaryOperator.LessOrEqual, BinaryOperator.Greater, BinaryOperator.GreaterOrEqual)

internal fun Checker.binary(
    binary: Binary,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val operator = binary.operator
    return when {
        operator == BinaryOperator.And || operator == BinaryOperator.Or -> {
            val left = condition(binary.left, scope)
            // The right side is only asked when the left one did not decide yet.
            val right = condition(binary.right, scope.knowing(knownWhen(left, holds = operator == BinaryOperator.And)))
            Logic(operator, left, right, BOOLEAN, binary.span)
        }

        operator == BinaryOperator.Equal || operator == BinaryOperator.NotEqual -> {
            equality(binary.left, binary.right, operator == BinaryOperator.NotEqual, binary.span, scope)
        }

        operator == BinaryOperator.Elvis -> {
            elvis(binary, expected, scope)
        }

        operator in comparisons -> {
            compare(synthOnce(binary.left, scope), operator, written(binary.right), binary.span, scope)
        }

        operator == BinaryOperator.In || operator == BinaryOperator.NotIn -> {
            membership(binary, scope)
        }

        else -> {
            operate(operator, synthOnce(binary.left, scope), binary.right, expected, binary.span, scope)
        }
    }
}

/** What the arithmetic [operator] makes of [left] and [right]. */
internal fun Checker.operate(
    operator: BinaryOperator,
    left: CheckedExpression,
    right: Expression,
    expected: TypeUse?,
    span: TextSpan,
    scope: Scope,
): CheckedExpression =
    callNamed(
        operatorNames.getValue(operator),
        left,
        CallSite(listOf(written(right)), expected, span, scope),
        operator = operator.symbol,
    )

internal fun Checker.condition(
    expression: Expression,
    scope: Scope,
): CheckedExpression = infer(expression, BOOLEAN, scope).also { expect(it, BOOLEAN) }

/** `x in c` is `c.contains(x)`. */
private fun Checker.membership(
    binary: Binary,
    scope: Scope,
): CheckedExpression {
    val element = synthOnce(binary.left, scope)
    val contains =
        callNamed(
            "contains",
            synthOnce(binary.right, scope),
            CallSite(listOf(CallArgument.Given(element)), BOOLEAN, binary.span, scope),
            operator = "in",
        )
    return if (binary.operator == BinaryOperator.NotIn) Not(contains, BOOLEAN, binary.span) else contains
}

private fun Checker.compare(
    left: CheckedExpression,
    operator: BinaryOperator,
    right: CallArgument,
    span: TextSpan,
    scope: Scope,
): CheckedExpression {
    val comparison = callNamed("compareTo", left, CallSite(listOf(right), INT, span, scope), operator = operator.symbol)
    return if (comparison.type == ERROR) Invalid(ERROR, span, listOf(comparison)) else Compare(comparison, operator, BOOLEAN, span)
}

/** `0 < x < 10`: each neighbouring pair holds, and every operand is worked out once, however many pairs read it. */
internal fun Checker.chain(
    chain: ChainedComparison,
    scope: Scope,
): CheckedExpression = pairs(synthOnce(chain.first, scope), chain.rest, scope)

private fun Checker.pairs(
    left: CheckedExpression,
    rest: List<Pair<BinaryOperator, Expression>>,
    scope: Scope,
): CheckedExpression {
    val (operator, right) = rest.first()
    val span = TextSpan(left.span.start, right.span.end)
    if (rest.size == 1) return compare(left, operator, written(right), span, scope)
    val value = synthOnce(right, scope)
    // Nothing to keep of a literal, which also still takes the type it is compared with.
    val repeats = value is Constant || value.type == ERROR
    val middle = if (repeats) value else LocalRead("\u0000between${right.span.start}", value.type, right.span)
    val first = compare(left, operator, if (repeats) written(right) else CallArgument.Given(middle), span, scope)
    val others = pairs(middle, rest.drop(1), scope)
    val whole = TextSpan(left.span.start, others.span.end)
    val both = Logic(BinaryOperator.And, first, others, BOOLEAN, whole)
    if (middle !is LocalRead || repeats) return both
    return Block(listOf(LetLine(CheckedBinding.Named(middle.name, middle.type), value, null)), both, BOOLEAN, whole)
}

private fun Checker.equality(
    left: Expression,
    right: Expression,
    negated: Boolean,
    span: TextSpan,
    scope: Scope,
): CheckedExpression {
    val first = synthOnce(left, scope)
    val second = infer(right, first.type.takeUnless { it == NULL }?.orNull(), scope)
    if (!comparable(first.type, second.type)) {
        report(span, "formula_type_mismatch", "A ${shown(first.type)} is never equal to a ${shown(second.type)}")
        return Invalid(ERROR, span, listOf(first, second))
    }
    return Equals(first, second, negated, BOOLEAN, span)
}

/** Whether a value of [a] can ever equal one of [b]: one fits the other, apart from null. */
internal fun Checker.comparable(
    a: TypeUse,
    b: TypeUse,
): Boolean {
    if (a == NULL || b == NULL) return true
    val first = a.nonNull()
    val second = b.nonNull()
    return fits(first, second) || fits(second, first)
}

private fun Checker.elvis(
    binary: Binary,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val left = infer(binary.left, expected?.orNull(), scope)
    val right = infer(binary.right, expected ?: left.type.nonNull().takeUnless { it == ERROR }, scope)
    val type = expected ?: join(left.type.nonNull(), right.type) ?: ERROR
    if (expected != null) expect(right, expected)
    return Elvis(left, right, type, binary.span)
}

internal fun Checker.unary(
    unary: Unary,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val value = unary.value
    return when {
        unary.operator == UnaryOperator.Not -> {
            Not(condition(value, scope), BOOLEAN, unary.span)
        }

        value is Literal && (value.value is LiteralValue.Integer || value.value is LiteralValue.Decimal) -> {
            literal(value.value, unary.span, expected, negative = true)
        }

        else -> {
            callNamed("unaryMinus", synthOnce(value, scope), CallSite(emptyList(), expected, unary.span, scope), operator = "-")
        }
    }
}

internal fun Checker.typeTest(
    node: TypeTestNode,
    scope: Scope,
): CheckedExpression {
    val value = synthOnce(node.value, scope)
    val tested = lower(node.type, scope, value.type)
    return TypeTest(value, tested, node.negated, BOOLEAN, node.span)
}

internal fun Checker.safeCast(
    node: SafeCastNode,
    scope: Scope,
): CheckedExpression {
    val value = synthOnce(node.value, scope)
    val tested = lower(node.type, scope, value.type)
    return SafeCast(value, tested, if (tested == ERROR) ERROR else tested.orNull(), node.span)
}
