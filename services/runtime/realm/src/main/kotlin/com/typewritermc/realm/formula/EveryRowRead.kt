package com.typewritermc.realm.formula

import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.EveryRow
import com.typewritermc.formula.execution.hasKeys
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.types.toSkir
import skirout.editor.v1.diagnostic.DiagnosticSeverity

/**
 * The warnings that the formula at [site] reads every stored row of a variable, which takes longer with each player who
 * has one. A variable without keys has one row at most.
 */
context(reads: RealmReads)
internal fun everyRowReads(site: FormulaSite): List<ContentFinding> {
    val checked = reads.read(CheckFormula(site.at))?.takeIf { it.problems.isEmpty() } ?: return emptyList()
    return checked.tree
        .everyRows()
        .map { it.variable }
        .distinct()
        .filter { valuesOf(reads).hasKeys(it.toSkir()) }
        .map { variable ->
            val name = SourceEvaluationEnvironment(reads).resourceName(variable)
            ContentFinding(
                code = "reads_every_row",
                message = "This reads all that is stored of `$name`. A `filter` with `==` on a key or the value reads only what it needs.",
                at = site.at,
                severity = DiagnosticSeverity.WARNING,
            )
        }
}

/** Each read in this of rows that nothing narrows down. */
private fun CheckedExpression.everyRows(): List<EveryRow> =
    listOfNotNull((this as? EveryRow)?.takeIf { it.keys.isEmpty() && it.value == null }) + parts.flatMap { it.everyRows() }
