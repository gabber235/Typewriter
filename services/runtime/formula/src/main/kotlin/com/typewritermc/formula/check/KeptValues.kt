package com.typewritermc.formula.check

import com.typewritermc.formula.syntax.Binding
import com.typewritermc.formula.syntax.Destructuring
import com.typewritermc.formula.syntax.Let
import com.typewritermc.formula.syntax.NameBinding
import com.typewritermc.formula.syntax.parseChanges
import skirout.editor.v1.type_catalog.TypeUse
import com.typewritermc.formula.syntax.Block as BlockNode

// Every `let` at the top level of changes goes on to the links of the entry. A chain has to know their names before it knows
// anything else of the changes, since those can read what an entry before them kept. Their types follow from the check.

/** The names these changes, written as [source], keep for the links of their entry. */
fun keptNames(source: String): Set<String> =
    (parseChanges(source).root as? BlockNode)
        ?.lines
        .orEmpty()
        .filterIsInstance<Let>()
        .flatMapTo(linkedSetOf()) { it.binding.written() }

internal fun Binding.written(): List<String> =
    when (this) {
        is NameBinding -> listOfNotNull(name.text.takeIf { it != "_" })
        is Destructuring -> parts.flatMap { it.written() }
    }

/**
 * The type of each value these checked changes keep. Where a `let ... else` can end them early, what they would name from there
 * on may be missing. An `else` that refuses ends nothing, since no link is followed then.
 */
fun CheckedFormula.kept(): Map<String, TypeUse> {
    val kept = linkedMapOf<String, TypeUse>()
    var mayEnd = false
    for (line in (tree as? Block)?.lines.orEmpty()) {
        if (line !is LetLine) continue
        if (line.otherwise?.refuses() == false) mayEnd = true
        line.binding.typed().forEach { (name, type) -> kept[name] = if (mayEnd && type != ERROR) type.orNull() else type }
    }
    return kept
}

/** What the changes last give the value they keep as [name], or null when they keep none. */
fun CheckedFormula.keptValue(name: String): CheckedExpression? =
    (tree as? Block)
        ?.lines
        .orEmpty()
        .filterIsInstance<LetLine>()
        .lastOrNull { line -> line.binding.typed().any { it.first == name } }
        ?.value

private fun CheckedExpression.refuses(): Boolean = this is Guard && (condition as? Constant)?.value == false

private fun CheckedBinding.typed(): List<Pair<String, TypeUse>> =
    when (this) {
        is CheckedBinding.Named -> listOf(name to type)
        is CheckedBinding.Fields -> fields.flatMap { (_, binding) -> binding.typed() }
        CheckedBinding.Ignored -> emptyList()
    }
