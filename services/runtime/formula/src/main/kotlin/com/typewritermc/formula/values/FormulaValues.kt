package com.typewritermc.formula.values

import com.typewritermc.authoring.MisfitCause
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.ValueVisitor
import com.typewritermc.authoring.ValueWalk
import com.typewritermc.authoring.expected
import com.typewritermc.authoring.open
import com.typewritermc.authoring.rootPosition
import com.typewritermc.authoring.typedAt
import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.UnreadMap
import com.typewritermc.formula.eval.UnreadSet
import com.typewritermc.formula.eval.refTo
import com.typewritermc.formula.eval.unread
import com.typewritermc.formula.formulaForm
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.InstancePath
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.scalarValue
import com.typewritermc.types.toResourceId
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.math.BigDecimal
import kotlin.time.Instant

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
    ): Any =
        when {
            kind != CollectionKind.SET -> items
            items.any { it.unread() != null } -> UnreadSet(items, at)
            else -> items.toCollection(LinkedHashSet())
        }

    override fun mapping(
        rows: List<Pair<Any?, Any?>>,
        at: ValueLocation,
    ): Any = if (rows.any { it.first.unread() != null }) UnreadMap(rows, at) else rows.toMap(LinkedHashMap())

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
        position: Position,
        use: TypeUse,
    ): Any = Deferred(position.at, body = use is TypeUse.FunctionWrapper)
}

/** Builds the default a record type declares, whose formulas are stored on that type. */
private class DefaultValueVisitor(
    private val owner: NamedTypeUse,
) : ValueVisitor<Any?> by FormulaValueVisitor {
    override fun deferred(
        position: Position,
        use: TypeUse,
    ): Any = Deferred(position.at, owner, body = use is TypeUse.FunctionWrapper)
}

/** The evaluation value of a stored value at [at] of the declared [type], over [checked], the evaluation's one reader catalog. */
fun DataValue.toFormulaValue(
    type: TypeUse,
    at: ValueLocation,
    checked: CheckedCatalog,
): Any? = Position(type, this, at).toFormulaValue(checked)

/** The evaluation value stored at this position, or in the defaults of [defaultsOf] when given. */
internal fun Position.toFormulaValue(
    checked: CheckedCatalog,
    defaultsOf: NamedTypeUse? = null,
): Any? = ValueWalk(checked, defaultsOf?.let(::DefaultValueVisitor) ?: FormulaValueVisitor).walk(this)

/**
 * A deferred value on first use: Evaluate gives its problems, context and purity gate, for a Var and a function alike.
 * Of the [context] values an evaluation holds, its Evaluate is keyed by those the formula there declares, so readers
 * that hold other context share one result.
 */
context(reads: QueryReads<ValueSource>)
fun Deferred.value(
    context: Map<String, Any?> = emptyMap(),
    time: (() -> Instant)? = null,
    run: FormulaRun? = null,
    path: InstancePath = InstancePath(),
): Any? = evaluated(at, context, time, run, defaultsOf, path).orThrowDependency(at)

/**
 * What evaluating the value at [at] gives, with the [context] values the formula there declares. [time] is called only
 * when something there reads the clock, and [run] is used only when something there rolls. Whoever asks runs in the copies
 * of [path], so it gets the value of the copy meant there, which the use can have filled in.
 */
context(reads: QueryReads<ValueSource>)
fun evaluated(
    at: ValueLocation,
    context: Map<String, Any?> = emptyMap(),
    time: (() -> Instant)? = null,
    run: FormulaRun? = null,
    defaultsOf: NamedTypeUse? = null,
    path: InstancePath = InstancePath(),
): Evaluation<Any?> {
    val (there, within) = valuesOf(reads).seenFrom(at, path)
    val inputs = declared(there, context, defaultsOf)
    return asked(time, run) { now, rolled -> Evaluate(there, inputs, defaultsOf, now, rolled, within) }
}

/** Where what is written at [at] is for whoever runs in the copies of [path], and the path it has itself. */
private fun ValueReads.seenFrom(
    at: ValueLocation,
    path: InstancePath,
): Pair<ValueLocation, InstancePath> {
    val copies = copies?.takeIf { path.segments.isNotEmpty() } ?: return at to InstancePath()
    val own = copies.pathOf(at.resource, path.segments)
    val given = copies.givenBy(at.resource, own)?.takeIf { export(at.resource) == at } ?: return at to InstancePath(own)
    return given to InstancePath(copies.pathOf(given.resource, own))
}

/**
 * The answer of [key], given a [time] and a [run] only once it says it needs them, so what neither reads the clock nor
 * rolls keeps one result however often it is read.
 */
context(reads: QueryReads<ValueSource>)
fun asked(
    time: (() -> Instant)?,
    run: FormulaRun?,
    key: (Instant?, FormulaRun?) -> Query<ValueSource, Evaluation<Any?>>,
): Evaluation<Any?> {
    var now: Instant? = null
    var rolled: FormulaRun? = null
    while (true) {
        val answer = reads.read(key(now, rolled))
        when ((answer as? Evaluation.Failed)?.reason) {
            FormulaFailure.NoTime if now == null && time != null -> now = time()
            FormulaFailure.NoRun if rolled == null && run != null -> rolled = run
            else -> return answer
        }
    }
}

/** Of the [context] values, those the formula at [at] declares. */
context(reads: QueryReads<ValueSource>)
private fun declared(
    at: ValueLocation,
    context: Map<String, Any?>,
    defaultsOf: NamedTypeUse?,
): Map<String, Any?> {
    if (context.isEmpty()) return context
    val site = reads.read(FormulasIn(at, defaultsOf)).firstOrNull { it.holder == at } ?: return emptyMap()
    val used =
        if (site.inherits) {
            reads
                .read(CheckFormula(site.at, defaultsOf))
                ?.reads
                ?.context
                .orEmpty()
        } else {
            emptySet()
        }
    return site.inputs(used).mapNotNull { slot -> slot.name.takeIf { it in context } }.associateWith { context[it] }
}

/**
 * The value of an evaluation a formula reads. A failure or a value that was not evaluated has its own finding at its
 * source, so the reader fails with Dependency, which reports nothing. A reader that is a member of a cycle never sees
 * the cycle's value: the graph gives it its own recovery value. A value that needs a time or a run makes its reader
 * need one.
 */
fun Evaluation<Any?>.orThrowDependency(at: ValueLocation): Any? =
    when (this) {
        is Evaluation.Value -> {
            value
        }

        is Evaluation.Failed -> {
            // These are not faults of the value read, so every reader up the line sees them as they are.
            val passes = reason is FormulaFailure.NoValue || reason == FormulaFailure.NoTime || reason == FormulaFailure.NoRun
            throw FailedEvaluation(if (passes) reason else FormulaFailure.Dependency(at.resource))
        }

        Evaluation.NotEvaluated -> {
            throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        }
    }

fun TypeUse.isVar(): Boolean = (this as? TypeUse.NamedWrapper)?.value?.definition == VarDefinition.id

/**
 * The type the schema declares at [path] of this record and the value stored there, or null when no schema reaches
 * it or the record's type is still pending. Where a formula gives a part of a plain Var, that type is the Var of it.
 * On the way, each stored named value's own type decides its fields, as the walk decides them, so a field of a union
 * case is found under the case its value names.
 */
fun AuthoringRecord.storedAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): Pair<TypeUse, DataValue>? = positionAt(owner, path, catalog)?.let { it.declared to it.value }

/** The position at [path] of this record, as [storedAt] finds it. */
internal fun AuthoringRecord.positionAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): Position? {
    catalog.completeTypeOf(owner, configuration) ?: return null
    return typedAt(owner, path, catalog)
}

/** A place inside what a formula gives: the value at [holder], a computed Var of [declared], and the [rest] of the path below it. */
data class ComputedAbove(
    val holder: ValueLocation,
    val declared: TypeUse,
    val rest: List<PathSegment>,
)

/**
 * The formula that gives what [path] of this record lies inside, or null when what lies there is stored. The path is the
 * one that place has while the value is written plainly: into a declared Var it goes through its `value`, and into a part
 * of a plain value straight on, since such a part has no Var of its own to a creator.
 */
fun AuthoringRecord.computedAbove(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): ComputedAbove? {
    catalog.completeTypeOf(owner, configuration) ?: return null
    var position = rootPosition(owner, path, catalog) ?: return null
    while (position.at.path.segments.size < path.segments.size) {
        if (position.isComputedVar) {
            val below = path.segments.drop(position.at.path.segments.size)
            val rest = if (position.computed) below else below.drop(1).takeIf { below.first() == VALUE_FIELD } ?: return null
            return ComputedAbove(position.at, position.declared, rest)
        }
        position = catalog.open(position).toward(path) ?: return null
    }
    return null
}

private val Position.isComputedVar: Boolean
    get() =
        (value as? DataValue.NamedWrapper)?.value?.actualType?.definition == VarComputedDefinition.id &&
            (computed || declared.expected.isVar())

private val VALUE_FIELD = PathSegment.createField(name = "value")
