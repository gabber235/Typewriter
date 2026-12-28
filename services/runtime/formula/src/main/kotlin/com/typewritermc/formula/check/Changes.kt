package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Assignment
import com.typewritermc.formula.syntax.Call
import com.typewritermc.formula.syntax.parseChanges
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.ScalarKind

internal val CHANGE_UNIT = ScalarKind.UNIT.use

/** Writes [value] to the row of the variable [target] reads. It reads the keys of that row as the locals [rowKey] names. */
internal data class Assign(
    val target: ResourceRead,
    val value: CheckedExpression,
    val onlyIfAbsent: Boolean,
    override val span: TextSpan,
) : CheckedExpression {
    override val type = CHANGE_UNIT
    override val parts: List<CheckedExpression> get() = target.parts + value
}

/** What the value of an assignment finds the [key] of its row by. No local has such a name, since it holds a colon. */
internal fun rowKey(key: String): String = "row:$key"

/** This read once its row is known, so that a key which is drawn or has an effect is worked out only for the write. */
private fun ResourceRead.sameRow(): ResourceRead =
    copy(keys = keys.mapValues { (key, value) -> LocalRead(rowKey(key), value.type, value.span) })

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
}

/** Every variable these changes can write, on any branch. */
fun CheckedFormula.writes(): Set<ResourceId> = buildSet { tree.collectWrites(this) }

private fun CheckedExpression.collectWrites(into: MutableSet<ResourceId>) {
    if (this is Assign) into += target.id
    parts.forEach { it.collectWrites(into) }
}

context(environment: FormulaEnvironment)
fun StoredFormula.checkChanges(
    writable: Set<ResourceId>,
    context: List<FunctionParameterUse> = emptyList(),
): CheckedChanges =
    CheckedChanges(
        Checker(environment, references, context, emptyList(), writable).run(parseChanges(source), CHANGE_UNIT),
    )

internal fun Checker.assignment(
    node: Assignment,
    scope: Scope,
): CheckedExpression {
    val target = infer(node.target, null, scope)
    if (target !is ResourceRead || target.id !in writable.orEmpty()) {
        report(node.target.span, "formula_not_writable", "Only a stored variable can be changed here")
        return Invalid(ERROR, node.span)
    }
    if (target.safe) {
        target.keys.values.forEach(::readsNull)
        return Invalid(ERROR, node.span)
    }
    val value =
        when (val operation = node.operation) {
            null -> infer(node.value, target.type, scope)
            else -> operate(operation, target.sameRow(), node.value, target.type, node.span, scope)
        }
    expect(value, target.type)
    return Assign(target, value, node.onlyIfAbsent, node.span)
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
