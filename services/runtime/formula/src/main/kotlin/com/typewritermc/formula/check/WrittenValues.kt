package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.BinaryOperator
import skirout.editor.v1.type_catalog.TypeUse

/**
 * A [value] a formula writes out and that reads nothing: a [KeyLiteral], or a value built from one. The formula
 * gets to it only while each of its [conditions] holds. Each condition is a whole Boolean expression that reads nothing but
 * what servers reported and the engine it runs on, in the slot of [EngineSlot.Local]. One that reads anything else is null,
 * since only running the formula tells.
 */
class WrittenValue(
    val value: CheckedExpression,
    val conditions: List<CheckedExpression?>,
)

/**
 * Every value this formula writes out by name, in the order it is written. One that `.orNull` or `isOnServer` only asks
 * servers about is not among them, since that formula says itself what happens where a server lacks it.
 */
fun CheckedExpression.writtenValues(): List<WrittenValue> {
    if (!writesLiteral()) return emptyList()
    val found = mutableListOf<WrittenValue>()
    WrittenValues(found).visit(this, Reach())
    return found
}

private fun CheckedExpression.writesLiteral(): Boolean = this is KeyLiteral || parts.any { it.writesLiteral() }

private class WrittenValues(
    private val found: MutableList<WrittenValue>,
) {
    fun visit(
        node: CheckedExpression,
        reach: Reach,
    ) {
        if (node.isConstant()) {
            (node.built() + node.literals()).distinct().mapTo(found) { WrittenValue(it, reach.conditions) }
        } else {
            inside(node, reach)
        }
    }

    private fun inside(
        node: CheckedExpression,
        reach: Reach,
    ) {
        when (node) {
            is If -> branch(node, reach)
            is When -> arms(node, reach)
            is Block -> lines(node, reach)
            is Lambda -> visit(node.body, reach.hiding(node.parameters.flatMap { it.names() } + node.contextNames(), node.span))
            is Elvis -> visitBoth(node.left, node.right, reach, reach.whenMissing(node.left))
            is Logic -> visitBoth(node.left, node.right, reach, reach.whenever(node.left, node.operator == BinaryOperator.And))
            is Guard -> guard(node, reach)
            is FunctionCall -> call(node, reach)
            else -> visitAll(node.parts, reach)
        }
    }

    private fun call(
        node: FunctionCall,
        reach: Reach,
    ) {
        val asksWhetherThere = node.function.reported && node.function.reads.let { it.orNull || it.presence }
        visitAll(node.parts.filterNot { asksWhetherThere && it is KeyLiteral }, reach)
    }

    private fun visitAll(
        nodes: List<CheckedExpression>,
        reach: Reach,
    ) = nodes.forEach { visit(it, reach) }

    private fun visitBoth(
        first: CheckedExpression,
        second: CheckedExpression,
        reach: Reach,
        after: Reach,
    ) {
        visit(first, reach)
        visit(second, after)
    }

    private fun branch(
        node: If,
        reach: Reach,
    ) {
        visit(node.condition, reach)
        if (node.binding == null) {
            visit(node.then, reach.whenever(node.condition))
            visit(node.otherwise, reach.whenever(node.condition, holds = false))
        } else {
            visit(node.then, reach.whenThere(node.condition).binding(LetLine(node.binding, node.condition, null)))
            visit(node.otherwise, reach.whenMissing(node.condition))
        }
    }

    private fun arms(
        node: When,
        reach: Reach,
    ) {
        node.subject?.let { visit(it, reach) }
        var rest = reach
        if (node.subject != null && node.subjectName != null) {
            rest = rest.binding(LetLine(CheckedBinding.Named(node.subjectName, node.subject.type), node.subject, null))
        }
        for (arm in node.arms) {
            visitAll(arm.patterns.filterIsInstance<CheckedPattern.Test>().map { it.condition }, rest)
            val matched = arm.matched(node)
            body(arm, (if (matched == null) rest else rest.whenever(matched)).hiding(arm.names(), node.span))
            val taken = listOfNotNull(matched, arm.guardOutside()).reduceOrNull { one, other -> logic(BinaryOperator.And, one, other) }
            if (taken != null) rest = rest.whenever(taken, holds = false)
        }
    }

    private fun body(
        arm: WhenArm,
        reach: Reach,
    ) {
        if (arm.guard == null) return visit(arm.body, reach)
        visitBoth(arm.guard, arm.body, reach, reach.whenever(arm.guard))
    }

    private fun lines(
        node: Block,
        reach: Reach,
    ) {
        var now = reach
        for (line in node.lines) {
            when (line) {
                is LetLine -> {
                    visit(line.value, now)
                    line.otherwise?.let {
                        visit(it, now.whenMissing(line.value))
                        now = now.whenThere(line.value)
                    }
                    now = now.binding(line.copy(otherwise = null))
                }

                is FunctionLine -> {
                    now = now.hiding(listOf(line.name), line.function.span)
                    visit(line.function, now)
                }

                is ExpressionLine -> {
                    visit(line.value, now)
                    if (line.value is Guard) now = now.whenever(line.value.condition)
                }
            }
        }
        visit(node.result, now)
    }

    private fun guard(
        node: Guard,
        reach: Reach,
    ) {
        visit(node.condition, reach)
        node.message?.let { visit(it, reach.whenever(node.condition, holds = false)) }
    }
}

/** What has to hold for a formula to get somewhere, and the [lines] that bind the names in scope there. */
private class Reach(
    val conditions: List<CheckedExpression?> = emptyList(),
    private val lines: List<LetLine> = emptyList(),
) {
    fun whenever(
        condition: CheckedExpression,
        holds: Boolean = true,
    ) = Reach(conditions + condition.split(holds).map { it.closedOver(lines) }, lines)

    fun whenThere(value: CheckedExpression) = whenever(value.isNull(negated = true))

    fun whenMissing(value: CheckedExpression) = whenever(value.isNull(negated = false))

    fun binding(line: LetLine) = Reach(conditions, lines + line)

    /** This, where each of [names] means something only a run of the formula knows. */
    fun hiding(
        names: List<String>,
        span: TextSpan,
    ) = Reach(conditions, lines + names.map { LetLine(CheckedBinding.Named(it, ERROR), Invalid(ERROR, span), null) })
}

private fun CheckedExpression.isNull(negated: Boolean) = Equals(this, Constant(null, NULL, span), negated, BOOLEAN, span)

private fun logic(
    operator: BinaryOperator,
    left: CheckedExpression,
    right: CheckedExpression,
) = Logic(operator, left, right, BOOLEAN, TextSpan(left.span.start, right.span.end))

/** The conditions that all hold exactly when this one [holds], so one that cannot be told hides no other. */
internal fun CheckedExpression.split(holds: Boolean): List<CheckedExpression> =
    when {
        this is Not -> value.split(!holds)
        this is Logic && operator == (if (holds) BinaryOperator.And else BinaryOperator.Or) -> left.split(holds) + right.split(holds)
        holds -> listOf(this)
        else -> listOf(Not(this, BOOLEAN, span))
    }

/** Whether the subject of [of] matches one of the patterns of this arm, or null when it always does. */
private fun WhenArm.matched(of: When): CheckedExpression? {
    if (CheckedPattern.Else in patterns) return null
    return patterns.mapNotNull { it.condition(of) }.reduceOrNull { one, other -> logic(BinaryOperator.Or, one, other) }
}

private fun CheckedPattern.condition(of: When): CheckedExpression? =
    when (this) {
        is CheckedPattern.Test -> condition
        is CheckedPattern.Is -> of.subject?.let { TypeTest(it, type, false, BOOLEAN, it.span) } ?: Invalid(BOOLEAN, of.span)
        CheckedPattern.Else -> null
    }

/** The names the patterns of this arm bind. */
internal fun WhenArm.names(): List<String> = patterns.filterIsInstance<CheckedPattern.Is>().flatMap { it.names() }

/** The guard as the arms after this one can ask it, which is not at all when it can read what a pattern here bound. */
private fun WhenArm.guardOutside(): CheckedExpression? = guard?.let { if (names().isEmpty()) it else Invalid(BOOLEAN, it.span) }

private fun CheckedPattern.Is.names(): List<String> = bindings.flatMap { (_, binding) -> binding.names() } + listOfNotNull(narrowed)

internal fun CheckedBinding.names(): List<String> =
    when (this) {
        is CheckedBinding.Named -> listOf(name)
        is CheckedBinding.Fields -> fields.flatMap { (_, binding) -> binding.names() }
        CheckedBinding.Ignored -> emptyList()
    }

internal fun Lambda.contextNames(): List<String> =
    (type as? TypeUse.FunctionWrapper)
        ?.value
        ?.context
        .orEmpty()
        .map { it.name }

/** This with the [lines] that bind what it reads in front of it, or null when it reads what only a run of the formula knows. */
private fun CheckedExpression.closedOver(lines: List<LetLine>): CheckedExpression? {
    if (!asksOnlyServers()) return null
    val needed = names().toMutableSet()
    val used = ArrayDeque<LetLine>()
    for (line in lines.asReversed()) {
        val bound = line.binding.names()
        if (bound.none { it in needed }) continue
        if (!line.value.asksOnlyServers()) return null
        needed -= bound.toSet()
        needed += line.value.names()
        used.addFirst(line)
    }
    if (needed.any { it != EngineSlot.Local.slot }) return null
    return if (used.isEmpty()) this else Block(used.toList(), this, type, span)
}

/** The names this reads. It is asked only of what binds none itself. */
private fun CheckedExpression.names(): Set<String> = if (this is LocalRead) setOf(name) else parts.flatMapTo(mutableSetOf()) { it.names() }

/** Whether this works out from values written in it, the names it reads and what servers reported. */
private fun CheckedExpression.asksOnlyServers(): Boolean = asksNothingElse && parts.all { it.asksOnlyServers() }

private val CheckedExpression.asksNothingElse: Boolean
    get() =
        when (this) {
            is Constant, is KeyLiteral, is LocalRead, is FieldRead, is Construct, is ListOf, is MapOf -> true
            is Equals, is Compare, is Logic, is Not, is Elvis, is TypeTest, is SafeCast -> true
            is If -> binding == null
            is FunctionCall -> !function.readsTime && !function.rolls && function.live == null
            else -> false
        }

private fun CheckedExpression.isConstant(): Boolean = canBeConstant && parts.all { it.isConstant() }

/** The largest values this constant builds from a literal. */
private fun CheckedExpression.built(): List<CheckedExpression> =
    when {
        !writesLiteral() -> emptyList()
        this is Construct || this is FunctionCall -> listOf(this)
        else -> parts.flatMap { it.built() }
    }

private fun CheckedExpression.literals(): List<KeyLiteral> = if (this is KeyLiteral) listOf(this) else parts.flatMap { it.literals() }
