package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.check.CheckedBinding
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.check
import com.typewritermc.formula.check.checkChanges
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.types.field
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The owners above a resource, nearest first: the one climb scopes share. It reads owners only, so a name changed in
 * some scope never reruns it, and it remembers where it has been, so an ownership loop ends; the loop itself is a
 * `relation_cycle` finding.
 */
data class OwnerChain(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, List<ResourceId>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<ResourceId> {
        val seen = linkedSetOf(resource)
        val values = valuesOf(reads)
        var owner = values.owner(resource)
        while (owner != null && seen.add(owner)) owner = values.owner(owner)
        return seen.drop(1)
    }
}

/** The formulas [resource] stores, read from its whole record along its current schema. */
data class FormulasOf(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, List<FormulaSite>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<FormulaSite> {
        val values = valuesOf(reads)
        val record = values.record(resource) ?: return emptyList()
        return record.formulaSites(resource, values.catalog)
    }
}

/** The checked formula at [at], or null when no formula is stored there or it is not checked. */
data class CheckFormula(
    val at: ValueLocation,
) : Query<ValueSource, CheckedFormula?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): CheckedFormula? {
        val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.at == at } ?: return null
        if (site.computedAtFunction) return null
        return with(SourceFormulaEnvironment(at, reads)) {
            if (site.changes) {
                val values = valuesOf(reads)
                val writable =
                    site.formula.references
                        .mapNotNull { it.target }
                        .filter { values.writable(it.toSkir()) }
                        .toSet()
                site.formula.checkChanges(writable, site.expected.context).formula
            } else {
                site.formula.check(site.expected)
            }
        }
    }
}

/**
 * The value at [at] with the [context] values its formula reads, keyed by both, after a formula's memo key
 * (formula-language.md, What a formula reads): a plain value as stored, a computed one by running its formula, and a
 * function's body as a function value without running it, whose reads land on whoever calls it. The one boundary: every
 * evaluation failure becomes [Evaluation.Failed], so it is memoized and never escapes to a reader. A formula with
 * problems, an impure one, or one whose context [context] does not fill, as a realm leaves it empty, is not evaluated.
 */
data class Evaluate(
    val at: ValueLocation,
    val context: Map<String, Any?> = emptyMap(),
) : Query<ValueSource, Evaluation<Any?>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Evaluation<Any?> =
        try {
            evaluate()
        } catch (failed: FailedEvaluation) {
            Evaluation.Failed(at, failed.reason)
        }

    context(reads: QueryReads<ValueSource>)
    private fun evaluate(): Evaluation<Any?> {
        val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.holder == at } ?: return Evaluation.Value(stored())
        if (site.computedAtFunction || site.changes) return Evaluation.NotEvaluated
        val checked = reads.read(CheckFormula(site.at)) ?: return Evaluation.NotEvaluated
        if (checked.problems.isNotEmpty()) return Evaluation.NotEvaluated
        if (checked.reads.stored && !valuesOf(reads).hasStoredValues) return Evaluation.NotEvaluated
        // Each read must have an input. An unused slot does not require the capability on this host.
        val slots = site.expected.context
        if (checked.reads.context.any { it !in context }) return Evaluation.NotEvaluated
        val locals = slots.filter { it.name in context }.associate { it.name to context[it.name] }
        if (site.body) {
            val parameters = site.expected.parameters.map { CheckedBinding.Named(it.name, it.type) }
            return Evaluation.Value(FunctionValue(checked.tree, parameters, locals, at))
        }
        return with(SourceEvaluationEnvironment(reads, locals)) { checked.tree.evaluate(locals, at) }
    }

    /** The plain value stored at [at], through the walk. A plain Var gives its value, which keeps T in its value field. */
    context(reads: QueryReads<ValueSource>)
    private fun stored(): Any? {
        val values = valuesOf(reads)
        val catalog = values.catalog
        val record = values.record(at.resource) ?: throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        val (type, value) = record.storedAt(at.resource, at.path, catalog) ?: throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        if (value == DataValue.UNFILLED) throw FailedEvaluation(FormulaFailure.Unfilled(at))
        val plain = (value as? DataValue.NamedWrapper)?.value?.takeIf { it.actualType.definition == VarValueDefinition.id }
        if (plain == null) {
            if (type.isVar()) throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
            return value.toFormulaValue(type, at, catalog)
        }
        val held = plain.actualType.arguments.first()
        val inner = (plain.payload as? DataValue.RecordWrapper)?.field("value") ?: DataValue.UNFILLED
        return inner.toFormulaValue(held, at.field("value"), catalog)
    }

    /** Sorted, so the value is equal whichever member a pass entered first, and readers keep early cutoff. */
    override fun onCycle(members: Set<GraphKey<*>>): Evaluation<Any?> =
        Evaluation.Failed(
            at,
            FormulaFailure.Cycle(
                members
                    .filterIsInstance<Evaluate>()
                    .map { it.at.resource }
                    .distinct()
                    .sortedBy { it.value },
            ),
        )
}
