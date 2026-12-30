package com.typewritermc.formula.values

import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.check.CheckedBinding
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.check
import com.typewritermc.formula.check.mayBeAbsent
import com.typewritermc.formula.check.nonNull
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.execution.variableOfThing
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.function
import com.typewritermc.types.toResourceId
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation

/**
 * [given] for this context slot, as the formulas at [at] read it. A function is given as its stored body, the form in
 * which it is also kept and sent, so here it becomes one a formula can call. It holds nothing of where it was made: its
 * names read what is published where it is called. A thing a chain brought that may be empty is empty once it was dropped.
 */
context(reads: QueryReads<ValueSource>)
fun FunctionParameterUse.readable(
    given: Any?,
    at: ValueLocation,
    environment: SourceEvaluationEnvironment,
): Any? {
    val held = type.nonNull()
    val function = held.function
    if (function == null || given !is RecordValue) return given?.takeUnless { mayBeAbsent && environment.isGone(held, it) }
    val body = environment.binding(held).fromValueAny(given, environment) as Formula
    val checked = reads.read(GivenFunction(body.stored(), function, at))
    val problems = checked.problems.map { it.message }
    if (problems.isNotEmpty() || checked.reads.undeclaredSlots.isNotEmpty()) {
        val named = OutputName.of(name)?.output ?: name
        val because = problems.ifEmpty { listOf("it reads what only the place it was given at knows") }.joinToString()
        throw FailedEvaluation(FormulaFailure.ProviderThrew("The function given as $named cannot run: $because"))
    }
    val slots = (function.context + function.parameters).map { CheckedBinding.Named(it.name, it.type) }
    return FunctionValue(checked.tree, slots, emptyMap(), at, path = environment.path)
}

/** Whether [given], as a [type], is a thing that was dropped. */
private fun SourceEvaluationEnvironment.isGone(
    type: TypeUse,
    given: Any,
): Boolean = variableOfThing(type)?.let { goneOf(thing(it.toResourceId(), given)) } != null

/** [body], given to the formulas at [at] as a [type], checked there, so one body given many times is checked once. */
private data class GivenFunction(
    val body: StoredFormula,
    val type: FunctionTypeUse,
    val at: ValueLocation,
) : Query<ValueSource, CheckedFormula> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): CheckedFormula = with(SourceFormulaEnvironment(at, reads)) { body.check(type) }
}

private fun Formula.stored() = StoredFormula(source, references.map { StoredReference(it.at, it.target.target, it.output, it.key) })
