package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Call
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.TypeUse

// `club.drop()` ends one thing: its fields go, what has it as a key goes, and what points to it becomes empty.

private const val DROP = "drop"

/** Ends the thing [target] of [variable], or nothing when it is null. */
internal data class Drop(
    val target: CheckedExpression,
    val variable: ResourceId,
    override val span: TextSpan,
) : CheckedExpression {
    override val type = CHANGE_UNIT
    override val parts: List<CheckedExpression> get() = listOf(target)
}

/** `club.drop()` or `drop(club)`, or null when [call] means a function that is called so, such as the one of a list. */
internal fun Checker.dropping(
    call: Call,
    scope: Scope,
): CheckedExpression? {
    val written = droppedBy(call, scope) ?: return null
    val target = synthOnce(written, scope)
    if (target.type == ERROR) return null
    val member = call.callee as? Member
    if (member != null) caret?.reach(member.name, null) { CaretPlace.Member(target, member.safe, scope) }
    val variable = environment.thingOf(target.type.nonNull())
    if (variable == null && environment.functions(DROP).any { solvedBefore(it, target.type.nonNull()) != null }) return null
    return if (droppable(target, variable, member?.safe == true, call.span)) {
        Drop(target, checkNotNull(variable), call.span)
    } else {
        Invalid(ERROR, call.span)
    }
}

/** What [call] would drop, or null when it does not have the form of a drop. */
private fun Checker.droppedBy(
    call: Call,
    scope: Scope,
): Expression? {
    val given = call.arguments.singleOrNull()
    val (named, written) =
        when (val callee = call.callee) {
            is Member -> if (call.arguments.isEmpty()) callee.name to callee.target else return null
            is Name -> if (given?.name == null && scope.find(DROP) == null) callee to given?.value else return null
            else -> return null
        }
    return written.takeIf { named.text == DROP && call.trailing == null && referenceAt[named.span] == null }
}

/** Whether [target] is a thing of [variable] that these changes can drop. What is wrong with it is reported otherwise. */
private fun Checker.droppable(
    target: CheckedExpression,
    variable: ResourceId?,
    safe: Boolean,
    span: TextSpan,
): Boolean {
    when {
        variable == null -> notDroppable(target, span)
        writable == null -> report(span, "formula_drop_outside_changes", "Only changes can drop something")
        target.type.isNullable && !safe -> readsNull(target)
        else -> return true
    }
    return false
}

private fun Checker.notDroppable(
    target: CheckedExpression,
    span: TextSpan,
) {
    val one = target is ResourceRead && environment.reference(target.id)?.stored == true
    val instead = if (one) ". For one value, write the value, as in `${written(target.span)} = ...`" else ""
    report(span, "formula_not_droppable", "Only what a variable with fields holds can be dropped$instead")
}

/**
 * Reports each use of a name whose thing was dropped before it for certain and never comes back. What was dropped only
 * perhaps, or is reached by another name, is found when the changes run, which refuses all of them.
 */
internal fun Checker.reportDropped(tree: CheckedExpression) {
    DroppedUses(::endsForGood) { read ->
        report(read.span, "formula_dropped", "`${written(read.span)}` was dropped before this, so it is gone here")
    }.after(tree, emptySet())
}

private class DroppedUses(
    private val endsForGood: (TypeUse) -> Boolean,
    private val used: (LocalRead) -> Unit,
) {
    /** The names whose thing is gone once [node] ran, given those that were [gone] before it. */
    fun after(
        node: CheckedExpression,
        gone: Set<String>,
    ): Set<String> =
        when (node) {
            is LocalRead -> {
                if (node.name in gone) used(node)
                gone
            }

            is Drop -> {
                val name = (node.target as? LocalRead)?.takeIf { endsForGood(it.type) }?.name
                after(node.target, gone) + setOfNotNull(name)
            }

            is Block -> {
                after(node.result, node.lines.fold(gone, ::afterLine))
            }

            is If -> {
                val asked = after(node.condition, gone)
                after(node.then, asked) intersect after(node.otherwise, asked)
            }

            // One of these may not run, or run more than once, so what it drops is not gone for certain after it.
            is When, is Lambda, is Elvis, is Logic -> {
                node.parts.forEach { after(it, gone) }
                gone
            }

            else -> {
                node.parts.fold(gone) { now, part -> after(part, now) }
            }
        }

    private fun afterLine(
        gone: Set<String>,
        line: CheckedLine,
    ): Set<String> {
        val after = line.parts.fold(gone) { now, part -> after(part, now) }
        return if (line is LetLine) after - line.binding.names() else after
    }
}
