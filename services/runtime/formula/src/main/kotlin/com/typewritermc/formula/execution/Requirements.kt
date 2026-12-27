package com.typewritermc.formula.execution

import com.typewritermc.authoring.field
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.evaluated
import com.typewritermc.stored.StoredWrite
import skirout.editor.v1.type_catalog.ValueLocation

internal const val REQUIREMENT_VALUE = "value"
internal const val REQUIREMENT_PREVIOUS = "previous"

/** The side of this write a requirement calls [name], or null when no row holds it. */
internal fun StoredWrite.input(name: String): Any? =
    when (name) {
        REQUIREMENT_VALUE -> value
        REQUIREMENT_PREVIOUS -> previous
        else -> error("A requirement does not read $name")
    }

/**
 * Judges the requirements on one value. [input] gives the value a rule reads by name and is asked only for names it reads.
 * It has no time and reads no rows: a rule that needs either is a finding, and is refused here rather than guessed.
 */
class Requirements(
    private val reads: QueryReads<ValueSource>,
    private val input: (String) -> Any?,
) {
    /** Why the requirement at [rule] refuses the value, or null when it holds. */
    fun refusal(rule: ValueLocation): String? =
        when (val holds = holds(rule)) {
            is Evaluation.Value -> if (holds.value == true) null else message(rule)
            is Evaluation.Failed -> "A requirement could not be checked: ${holds.reason}"
            Evaluation.NotEvaluated -> "A requirement could not be checked"
        }

    fun holds(rule: ValueLocation): Evaluation<Any?> = answer(rule.field("condition"))

    fun message(rule: ValueLocation): String {
        val said = (answer(rule.field("message")) as? Evaluation.Value)?.value as? String
        return said?.takeIf { it.isNotBlank() } ?: "Requirement failed"
    }

    private fun answer(at: ValueLocation): Evaluation<Any?> = reads.answerFor(at, input)
}

/**
 * What the value at [at] is for one stored value alone. [input] gives what its formula reads by name and is asked only
 * for names it reads. It has no time and reads no rows, so the answer changes only with that value or the content.
 */
internal fun QueryReads<ValueSource>.answerFor(
    at: ValueLocation,
    input: (String) -> Any?,
): Evaluation<Any?> {
    val site = read(FormulasIn(at)).firstOrNull { it.holder == at } ?: return evaluated(at)
    val checked = read(CheckFormula(site.at))
    if (checked == null || checked.problems.isNotEmpty() || checked.reads.stored || checked.reads.reported) return Evaluation.NotEvaluated
    val locals = checked.reads.context.associateWith(input)
    // Not kept as an answer of the graph: every write brings other values, and the graph outlives them.
    return with(SourceEvaluationEnvironment(this, locals, place = at, run = FormulaRun.Once)) { checked.tree.evaluate(locals, at) }
}
