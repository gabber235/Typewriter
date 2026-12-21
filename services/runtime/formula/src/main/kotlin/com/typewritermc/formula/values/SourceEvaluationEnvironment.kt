package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.eval.CatalogEvaluationEnvironment
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.refTo
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.execution.variablePlace
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.use
import com.typewritermc.types.ResourceId
import com.typewritermc.types.named
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation

/**
 * What evaluation asks a source, built per query run, so every read lands on the running query: a field through its
 * stored value, a name through its export's evaluation, and a deferred value through Evaluate at its location, keyed by
 * the [context] values the formula there declares.
 */
class SourceEvaluationEnvironment private constructor(
    private val reads: QueryReads<ValueSource>,
    private val values: ValueReads,
    private val context: Map<String, Any?>,
) : CatalogEvaluationEnvironment(values.catalog, values.bindings) {
    constructor(
        reads: QueryReads<ValueSource>,
        context: Map<String, Any?> = emptyMap(),
    ) : this(reads, valuesOf(reads), context)

    override fun evaluateDeferred(value: Deferred): Any? = with(reads) { value.value(context) }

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
            val type = (catalog.resolve(ProtagonistDefinition.id.use()) as Resolution.Ready).value
            val subject = context["protagonist"] ?: throw dependency(at)
            val player = values.bindings.bind(type).fromValueAny(subject, this) as Protagonist
            val place = variablePlace(resource, at.path, player)
            val wire = StoredCodec(catalog, values.bindings).wire(place)
            val row = values.storedRow(wire)
            if (row != null) return row.toFormulaValue(reads.read(NamedAs(at.resource)) ?: throw dependency(at), at, catalog)
        }
        return with(reads) { evaluated(at, context) }.orThrowDependency(at)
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

    override fun ensureCurrent() = reads.ensureCurrent()

    private fun dependency(at: ValueLocation) = FailedEvaluation(FormulaFailure.Dependency(at.resource))
}
