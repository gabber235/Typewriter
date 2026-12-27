package com.typewritermc.formula.testing

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.of
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.valuePrefix
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.payload
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

// A source of records that is not the realm, over the evaluation world, as an engine reads an applied publication: the
// value queries run on a graph over it exactly as they run on the realm's.

/**
 * Records by resource and what naming each reads ([exports]), over [evaluationCatalog]. Every name a
 * stored formula holds is a reference, so a name without one names nothing.
 */
data class RecordSource(
    override val records: Map<ResourceId, AuthoringRecord>,
    val exports: Map<ResourceId, CompiledExport> = emptyMap(),
    val owners: Map<ResourceId, ResourceId> = emptyMap(),
) : ValueSource {
    override fun values(reads: QueryReads<ValueSource>): ValueReads = RecordSourceReads(reads)
}

/** The stored record of a resource whose native value is [value] of the code type [type], as its binding encodes it. */
fun sourceRecord(
    type: TypeUse,
    value: Any,
): AuthoringRecord {
    @Suppress("UNCHECKED_CAST")
    val encoded = (binding(type) as NativeBinding<Any?>).encode(value) as DataValue.NamedWrapper
    return AuthoringRecord.of(TypeSelection.of(encoded.actualType), (encoded.payload as DataValue.RecordWrapper).value)
}

/** This source as one publication, which a run reads its fields from. */
fun RecordSource.execution(): ExecutionValues =
    GraphWork.counted(record = {}) { work ->
        val reads = values(TrackedGraph<ValueSource>(this).pin(work))
        ExecutionValues(records, exports, reads.catalog, reads.bindings, reads.functions, reads.typeNames, reads.typeExtensions)
    }

/** Each answer a tracked read: a record and a value through the rows of [RecordValues] under them. */
private data class TestOwner(
    val resource: ResourceId,
) : com.typewritermc.formula.graph.InputKey<RecordSource, ResourceId?> {
    override fun read(environment: RecordSource): ResourceId? = environment.owners[resource]
}

private class RecordSourceReads(
    private val reads: QueryReads<ValueSource>,
) : ValueReads {
    @OptIn(UntrackedEnvironment::class)
    private val source: RecordSource get() = reads.environment as RecordSource

    override val catalog: CheckedCatalog get() = evaluationCatalog

    override val bindings: NativeBindingRegistry get() = evaluationBindings

    override val functions: Map<String, List<FormulaFunction>> get() = evaluationFunctions

    override val typeNames: Map<String, List<CatalogType>> get() = evaluationTypeNames

    override val typeExtensions: Set<ExtensionName> get() = setOf(EVALUATION_EXTENSION)

    override fun owner(resource: ResourceId): ResourceId? = reads.read(TestOwner(resource))

    override fun record(resource: ResourceId): AuthoringRecord? {
        reads.follow(RecordValues, ValueLocation.of(resource).valuePrefix)
        return source.records[resource]
    }

    override fun value(at: ValueLocation): Availability<DataValue> {
        reads.follow(RecordValues, at.valuePrefix)
        val stored = source.records[at.resource]?.storedAt(at.resource, at.path, catalog)?.second
        return if (stored == null || stored == DataValue.UNFILLED) Availability.Unavailable(listOf(at)) else Availability.Available(stored)
    }

    override fun resourceType(resource: ResourceId): CheckedType? =
        record(resource)?.let { catalog.completeTypeOf(resource, it.configuration) }

    override fun names(
        at: ValueLocation,
        name: String,
    ): List<ResourceId> = emptyList()

    override fun exportOf(resource: ResourceId): CompiledExport? {
        record(resource)
        return source.exports[resource]
    }
}
