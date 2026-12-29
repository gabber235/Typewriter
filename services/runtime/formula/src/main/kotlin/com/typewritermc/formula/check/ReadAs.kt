package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name

/**
 * Which value of a variable a formula asks for by a word right behind it. Without one it reads what fits where it stands:
 * what is saved in `Changes`, and what it reads as now anywhere else.
 */
enum class ReadAs(
    val word: String,
) {
    /** What is saved, or the default. */
    SAVED("saved"),

    /** What it reads as now, with the overrides in force. */
    CURRENT("current"),

    /** What the overrides in force make of it, or null without any. */
    OVERRIDDEN("overridden"),
    ;

    companion object {
        fun of(word: String): ReadAs? = entries.firstOrNull { it.word == word }
    }
}

/** `gate.saved` or `club.bank.current`, or null when [target] is no value a variable keeps or [name] is another word. */
internal fun Checker.askedAs(
    target: CheckedExpression,
    name: Name,
    span: TextSpan,
): CheckedExpression? {
    val asked = ReadAs.of(name.text)?.takeIf { keeps(target) } ?: return null
    val type = if (asked == ReadAs.OVERRIDDEN) target.type.orNull() else target.type
    return if (target is ThingRead) {
        target.copy(
            asked = asked,
            type = type,
            span = span,
        )
    } else {
        (target as ResourceRead).copy(asked = asked, type = type, span = span)
    }
}

/** Whether [target] reads one value that a variable keeps, without saying which one yet. */
internal fun Checker.keeps(target: CheckedExpression): Boolean =
    when (target) {
        is ThingRead -> !target.isKey && target.asked == null
        is ResourceRead -> target.asked == null && environment.reference(target.id)?.let { it.stored && it.fields == null } == true
        else -> false
    }
