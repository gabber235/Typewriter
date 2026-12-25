package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.eval.CatalogEvaluationEnvironment
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.refTo
import com.typewritermc.formula.execution.variablePlace
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.stableRandom
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.named
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import kotlin.random.Random
import kotlin.time.Instant

/**
 * What evaluation asks a source, built per query run, so every read lands on the running query: a field through its
 * stored value, a name through its export's evaluation, and a deferred value through Evaluate at its location, keyed by
 * the [context] values the formula there declares. [time] gives the one time everything here is evaluated at, and is
 * called only when something reads the clock; without it, what reads the clock has no answer. [place] is where the formula
 * running here stands and [run] what runs it, which decide what it rolls; without a run, what rolls has no answer.
 */
class SourceEvaluationEnvironment private constructor(
    private val reads: QueryReads<ValueSource>,
    private val values: ValueReads,
    private val context: Map<String, Any?>,
    private val time: (() -> Instant)?,
    private val place: ValueLocation?,
    private val run: FormulaRun?,
) : CatalogEvaluationEnvironment(values.catalog, values.bindings) {
    constructor(
        reads: QueryReads<ValueSource>,
        context: Map<String, Any?> = emptyMap(),
        time: (() -> Instant)? = null,
        place: ValueLocation? = null,
        run: FormulaRun? = null,
    ) : this(reads, valuesOf(reads), context, time, place, run)

    override fun resolve(value: Any?): Any? =
        if (value is DeferredQuery) {
            when (val outcome = with(reads) { asked(time, run) { now, rolled -> value.query.copy(now = now, run = rolled) } }) {
                is Evaluation.Failed -> throw FailedEvaluation(outcome.reason, origin = outcome)
                else -> outcome.orThrowDependency(value.at)
            }
        } else {
            super.resolve(value)
        }

    override fun evaluateDeferred(value: Deferred): Any? = with(reads) { value.value(context, time, run) }

    override val now: Instant get() = time?.invoke() ?: throw FailedEvaluation(FormulaFailure.NoTime)

    override val random: Random by lazy {
        val from = ValueLocation.serializer.toJsonCode(checkNotNull(place) { "Only a formula at a place can roll" })
        when (run) {
            null -> throw FailedEvaluation(FormulaFailure.NoRun)
            FormulaRun.Once -> stableRandom(from)
            is FormulaRun.Of -> stableRandom(run.id, from)
        }
    }

    /** The stored value of [field] on [resource] as the walk builds it: a Var or function typed field stays deferred. */
    override fun fieldOf(
        resource: ResourceId,
        field: String,
    ): Any? {
        val at = ValueLocation.of(resource.toSkir()).field(field)
        val type = values.resourceType(resource.toSkir()) ?: throw dependency(at)
        val declared =
            type.schema.fields
                .singleOrNull { it.key == field }
                ?.type ?: throw dependency(at)
        val value =
            when (val stored = values.value(at)) {
                is Availability.Available -> stored.value
                is Availability.Unavailable -> throw FailedEvaluation(FormulaFailure.Unfilled(at))
                is Availability.Failed -> throw dependency(at)
            }
        return value.toFormulaValue(declared, at, catalog)
    }

    override fun exported(resource: ResourceId): Any? {
        val at = values.export(resource.toSkir()) ?: return refTo(resource)
        if (values.writable(at.resource)) {
            val place = values.variablePlace(resource, at.path, context, this)
            values.storedValue(place, at, reads)?.let { return it }
        }
        return with(reads) { evaluated(at, context, time, run) }.orThrowDependency(at)
    }

    override fun typeName(id: TypeDefinitionId): String? =
        values.typeNames.entries
            .firstOrNull { (_, types) -> types.any { it.type.named?.definition == id } }
            ?.key

    /** The name a creator gave [id], or its id when it has none. */
    override fun resourceName(id: ResourceId): String {
        val at = ValueLocation.of(id.toSkir()).field("name")
        val stored = (values.value(at) as? Availability.Available)?.value
        return (stored as? DataValue.StringValueWrapper)?.value ?: id.value
    }

    override fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = values.live(key)

    override fun <T : Live> liveAll(declaration: String): List<T> = values.liveAll(declaration)

    override fun ensureCurrent() = reads.ensureCurrent()

    private fun dependency(at: ValueLocation) = FailedEvaluation(FormulaFailure.Dependency(at.resource))
}
