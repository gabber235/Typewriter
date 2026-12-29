package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Assignment
import com.typewritermc.formula.syntax.Call
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.everyPart
import com.typewritermc.formula.syntax.parseChanges
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.ScalarKind

internal val CHANGE_UNIT = ScalarKind.UNIT.use

/**
 * Writes [value] to what [target] reads of [variable]: its row, or one field of a thing. It reads the keys of that row, or
 * that thing, as the locals [rowKey] names.
 */
internal data class Assign(
    val target: CheckedExpression,
    val variable: ResourceId,
    val value: CheckedExpression,
    val onlyIfAbsent: Boolean,
    override val span: TextSpan,
) : CheckedExpression {
    override val type = CHANGE_UNIT
    override val parts: List<CheckedExpression> get() = target.parts + value
}

/** What the value of an assignment finds the [key] of its row by. No local has such a name, since it holds a colon. */
internal fun rowKey(key: String): String = "row:$key"

/** What the value of an assignment finds the thing by whose field is written. */
internal val rowThing: String = rowKey("")

/** This read once its row is known, so that a key which is drawn or has an effect is worked out only for the write. */
private fun CheckedExpression.sameRow(): CheckedExpression =
    when (this) {
        is ResourceRead -> copy(keys = keys.mapValues { (key, value) -> LocalRead(rowKey(key), value.type, value.span) })
        is ThingRead -> copy(target = LocalRead(rowThing, target.type, target.span))
        else -> this
    }

/** What stands before a `?.` in this read, through which nothing can be written, or nothing when it has none. */
private fun CheckedExpression.throughNull(): Collection<CheckedExpression> =
    when {
        this is ResourceRead && safe -> keys.values
        this is ThingRead && safe -> listOf(target)
        else -> emptyList()
    }

internal data class Guard(
    val condition: CheckedExpression,
    val message: CheckedExpression?,
    override val span: TextSpan,
) : CheckedExpression {
    override val type = CHANGE_UNIT
    override val parts: List<CheckedExpression> get() = listOfNotNull(condition, message)
}

class CheckedChanges internal constructor(
    val formula: CheckedFormula,
) {
    val problems get() = formula.problems
    val guarded get() = "require" in formula.reads.providers

    val writes: Set<ResourceId> by lazy { formula.writes() }

    /** Whether these can drop something. Any variable that points to it can refuse that. */
    val drops: Boolean by lazy { formula.tree.drops() }
}

private fun CheckedExpression.drops(): Boolean = this is Drop || parts.any { it.drops() }

/** Every variable these changes can write, on any branch. */
fun CheckedFormula.writes(): Set<ResourceId> = buildSet { tree.collectWrites(this) }

private fun CheckedExpression.collectWrites(into: MutableSet<ResourceId>) {
    if (this is Assign) into += variable
    if (this is Make) into += variable
    if (this is Drop) into += variable
    parts.forEach { it.collectWrites(into) }
}

/**
 * The [variables] that changes write by name and whether they drop a thing, anywhere in them. It is found in the text, since the
 * first line already has to know it.
 */
internal class Changing(
    val variables: Set<ResourceId>,
    val drops: Boolean,
)

internal fun Checker.changing(changes: Expression): Changing {
    val parts = changes.everyPart().toList()
    return Changing(
        parts.filterIsInstance<Assignment>().mapNotNullTo(hashSetOf()) {
            it.target
                .written()
                .firstNotNullOfOrNull(referenceAt::get)
                ?.target
        },
        parts.any { it is Call && it.droppedTarget() != null },
    )
}

/**
 * Where the name can stand of the variable a change of this writes, as in `alice.party` and `rank(guild, alice)`. A dot is
 * part of the name when a book stands before it.
 */
private fun Expression.written(): List<TextSpan> =
    when (this) {
        is Name -> listOf(span)
        is Member -> listOf(span, name.span)
        is Call -> callee.written()
        else -> emptyList()
    }

/**
 * Whether [resource] can give another value further on in these changes. A drop empties everything that points to what it
 * ends, and what a formula gives can follow any row.
 */
internal fun Checker.canChange(resource: ResourceId): Boolean {
    val changing = changing ?: return false
    if (resource in changing.variables || environment.isComputed(resource)) return true
    return changing.drops && environment.reference(resource)?.stored == true
}

context(environment: FormulaEnvironment)
fun StoredFormula.checkChanges(
    writable: Set<ResourceId>,
    context: List<FunctionParameterUse> = emptyList(),
): CheckedChanges =
    CheckedChanges(
        Checker(environment, this, context, emptyList(), writable).run(parseChanges(source), CHANGE_UNIT),
    )

internal fun Checker.assignment(
    node: Assignment,
    scope: Scope,
): CheckedExpression {
    val target = infer(node.target, null, scope)
    val variable = writtenBy(target, node.target.span) ?: return Invalid(ERROR, node.span)
    target.throughNull().ifEmpty { null }?.let {
        it.forEach(::readsNull)
        return Invalid(ERROR, node.span)
    }
    val value =
        when (val operation = node.operation) {
            null -> infer(node.value, target.type, scope)
            else -> operate(operation, target.sameRow(), node.value, target.type, node.span, scope)
        }
    expect(value, target.type)
    return Assign(target, variable, value, node.onlyIfAbsent, node.span)
}

internal fun Checker.requirement(
    node: Call,
    scope: Scope,
): CheckedExpression {
    trace.providers += "require"
    if (node.arguments.size !in 1..2 || node.trailing != null || node.arguments.any { it.name != null }) {
        report(node.span, "formula_guard_arguments", "A requirement needs a condition and an optional message")
        return Invalid(ERROR, node.span)
    }
    val condition = condition(node.arguments.first().value, scope)
    val message = node.arguments.getOrNull(1)?.let { infer(it.value, TEXT, scope).also { value -> expect(value, TEXT) } }
    return Guard(condition, message, node.span)
}
