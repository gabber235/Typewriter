package com.typewritermc.formula.values

import com.typewritermc.authoring.MisfitCause
import com.typewritermc.authoring.ValueVisitor
import com.typewritermc.authoring.ValueWalk
import com.typewritermc.authoring.typedAt
import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.refTo
import com.typewritermc.formula.formulaForm
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.scalarValue
import com.typewritermc.types.toResourceId
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.math.BigDecimal

/**
 * Builds evaluation values over the one schema walk. A value that does not fit its type stops the walk with
 * Dependency, since FitOf reports it at its source; an unfilled value stops it with Unfilled. A Var or function typed
 * position stays a [Deferred] until a formula uses it.
 */
object FormulaValueVisitor : ValueVisitor<Any?> {
    override fun problem(
        at: ValueLocation,
        code: String,
        cause: MisfitCause,
    ): Nothing = throw FailedEvaluation(FormulaFailure.Dependency(at.resource))

    override fun placeholder(at: ValueLocation): Nothing = throw FailedEvaluation(FormulaFailure.Dependency(at.resource))

    override fun unfinished(at: ValueLocation): Nothing = throw FailedEvaluation(FormulaFailure.Unfilled(at))

    override fun nullValue(at: ValueLocation): Any? = null

    override fun scalar(
        value: DataValue,
        kind: ScalarKind,
        at: ValueLocation,
    ): Any? = value.scalarValue(kind).let { if (it is BigDecimal) it.formulaForm() else it }

    override fun link(
        link: DataValue.LinkWrapper,
        at: ValueLocation,
    ): Any =
        refTo(
            link.value.target.resource
                .toResourceId(),
        )

    override fun sequence(
        kind: CollectionKind,
        items: List<Any?>,
        at: ValueLocation,
    ): Any = if (kind == CollectionKind.SET) items.toCollection(LinkedHashSet()) else items

    override fun mapping(
        rows: List<Pair<Any?, Any?>>,
        at: ValueLocation,
    ): Any = rows.toMap(LinkedHashMap())

    override fun record(
        actual: TypeUse,
        fields: Map<String, Any?>,
        at: ValueLocation,
    ): Any = RecordValue(actual, fields)

    override fun named(
        actual: TypeUse,
        payload: Any?,
        at: ValueLocation,
    ): Any = NamedValue(actual, payload)

    override fun defers(use: TypeUse): Boolean = use.isVar() || use is TypeUse.FunctionWrapper

    override fun deferred(
        value: DataValue,
        use: TypeUse,
        at: ValueLocation,
    ): Any = Deferred(at)
}

/** The evaluation value of a stored value at [at] of the declared [type], over [checked], the evaluation's one reader catalog. */
fun DataValue.toFormulaValue(
    type: TypeUse,
    at: ValueLocation,
    checked: CheckedCatalog,
): Any? = ValueWalk(checked, FormulaValueVisitor).walk(this, type, at)

/**
 * A deferred value on first use: Evaluate gives its problems, context and purity gate, for a Var and a function alike.
 * Of the [context] values an evaluation holds, its Evaluate is keyed by those the formula there declares, so readers
 * that hold other context share one result.
 */
context(reads: QueryReads<ValueSource>)
fun Deferred.value(context: Map<String, Any?> = emptyMap()): Any? = evaluated(at, context).orThrowDependency(at)

/** What evaluating the value at [at] gives, with the [context] values the formula there declares. */
context(reads: QueryReads<ValueSource>)
fun evaluated(
    at: ValueLocation,
    context: Map<String, Any?>,
): Evaluation<Any?> {
    if (context.isEmpty()) return reads.read(Evaluate(at))
    val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.holder == at } ?: return reads.read(Evaluate(at))
    val used =
        if (site.inherits) {
            reads
                .read(CheckFormula(site.at))
                ?.reads
                ?.context
                .orEmpty()
        } else {
            emptySet()
        }
    val declared = site.inputs(used)
    return reads.read(Evaluate(at, declared.mapNotNull { slot -> slot.name.takeIf { it in context } }.associateWith { context[it] }))
}

/**
 * The value of an evaluation a formula reads. A failure or a value that was not evaluated has its own finding at its
 * source, so the reader fails with Dependency, which reports nothing. A reader that is a member of a cycle never sees
 * the cycle's value: the graph gives it its own recovery value.
 */
fun Evaluation<Any?>.orThrowDependency(at: ValueLocation): Any? =
    when (this) {
        is Evaluation.Value -> {
            value
        }

        is Evaluation.Failed -> {
            // No live value is not a fault of the value read, so every reader up the line sees it as it is.
            throw FailedEvaluation(reason as? FormulaFailure.NoValue ?: FormulaFailure.Dependency(at.resource))
        }

        Evaluation.NotEvaluated -> {
            throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        }
    }

fun TypeUse.isVar(): Boolean = (this as? TypeUse.NamedWrapper)?.value?.definition == VarDefinition.id

/**
 * The type the schema declares at [path] of this record and the value stored there, or null when no schema reaches
 * it or the record's type is still pending. On the way, each stored named value's own type decides its fields, as the
 * walk decides them, so a field of a union case is found under the case its value names.
 */
fun AuthoringRecord.storedAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): Pair<TypeUse, DataValue>? {
    catalog.completeTypeOf(owner, configuration) ?: return null
    val position = typedAt(owner, path, catalog) ?: return null
    return position.declared to position.value
}
