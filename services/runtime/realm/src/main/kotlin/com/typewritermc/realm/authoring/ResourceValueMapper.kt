package com.typewritermc.realm.authoring

import com.typewritermc.authoring.LocatedPortableValue
import com.typewritermc.authoring.append
import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.field
import com.typewritermc.authoring.id
import com.typewritermc.authoring.item
import com.typewritermc.authoring.locate
import com.typewritermc.authoring.mapKey
import com.typewritermc.authoring.mapValue
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.record
import com.typewritermc.authoring.root
import com.typewritermc.authoring.validateStructure
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Fit
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.fits
import com.typewritermc.types.endpoint
import com.typewritermc.types.field
import com.typewritermc.types.fields
import com.typewritermc.types.isInstantiable
import com.typewritermc.types.items
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import com.typewritermc.types.storedUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import com.typewritermc.types.widest
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.catalog.EndpointCardinality
import skirout.editor.v1.catalog.EndpointDefinition
import skirout.editor.v1.catalog.EndpointSlot
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.diagnostic.StructuralResult
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.ConcurrentHashMap

internal data class StoredDeclaredEdge(
    val physicalId: String,
    val relation: RelationId,
    val source: ResourceId,
    val target: ResourceId,
    val sourceLocation: ValuePath?,
    val targetLocation: ValuePath?,
)

internal data class ProjectionResult(
    val projections: List<LinkProjection>,
    /** Hard problems: the link does not exist as a stored fact (endpoint, target or source is wrong). */
    val problems: List<ValueProblem>,
    /**
     * Links that exist but do not fit their holder's current schema. A holder's schema can change through another
     * resource or a new generation, so the link still projects and the misfit is judged like any other.
     */
    val fit: List<ValueProblem> = emptyList(),
)

/**
 * What the catalog says about one stored link: what it projects to, or the hard problem that keeps it from projecting,
 * and whether it fits its holder's current schema, which a link that projects can also fail.
 */
internal data class LinkJudgement(
    val occurrence: LinkOccurrence,
    val projection: LinkProjection? = null,
    val problem: ValueProblem? = null,
    val fit: ValueProblem? = null,
)

/** Each endpoint of these contracts, with the contract and the end it is. */
private fun List<RelationContract>.byEndpoint(): Map<EndpointId, List<Pair<RelationContract, EndpointSlot>>> =
    flatMap { contract ->
        listOf(
            contract.first.id to (contract to contract.first.slot),
            contract.second.id to (contract to contract.second.slot),
        )
    }.groupBy({ it.first }, { it.second })

internal data class DeclaredLinkEvidence(
    val values: List<ValueLocation>,
    val memberships: List<ValueLocation>,
    val forms: List<ValueLocation>,
)

internal class LinkSchemaCapabilities(
    private val catalog: CheckedCatalog,
) {
    private val cache = ConcurrentHashMap<Pair<TypeUse, EndpointId>, Boolean>()

    fun contains(
        use: TypeUse,
        endpoint: EndpointId,
    ): Boolean = cache.computeIfAbsent(use to endpoint) { contains(it.first, it.second, emptySet(), 0) }

    private fun contains(
        use: TypeUse,
        endpoint: EndpointId,
        visited: Set<TypeUse>,
        depth: Int,
    ): Boolean {
        if (depth >= MAX_SCHEMA_CAPABILITY_DEPTH) return true
        val nonNull = if (use is TypeUse.NullableWrapper) use.value.value else use
        if (nonNull in visited) return false
        val resolved = catalog.resolve(nonNull) as? Resolution.Ready ?: return true
        val nextVisited = visited + nonNull
        return when (val representation = resolved.value.schema.representation) {
            is ResolvedRepresentation.LinkWrapper -> {
                representation.value.endpoint == endpoint
            }

            is ResolvedRepresentation.RecordWrapper -> {
                !representation.isInstantiable() ||
                    representation.value.fields.any { contains(it.type, endpoint, nextVisited, depth + 1) }
            }

            is ResolvedRepresentation.SequenceWrapper -> {
                contains(representation.value.item, endpoint, nextVisited, depth + 1)
            }

            is ResolvedRepresentation.MappingWrapper -> {
                contains(representation.value.key, endpoint, nextVisited, depth + 1) ||
                    contains(representation.value.value, endpoint, nextVisited, depth + 1)
            }

            else -> {
                false
            }
        }
    }
}

internal sealed interface CounterpartBinding {
    data class Scalar(
        val location: ValueLocation,
    ) : CounterpartBinding

    data class Collection(
        val location: ValueLocation,
    ) : CounterpartBinding

    data object ExplicitChoice : CounterpartBinding

    data object Missing : CounterpartBinding
}

/**
 * Derives relation occurrences and canonical graph projections from authored resource fields.
 *
 * An occurrence identifies the exact endpoint and value location that authors can edit. Projection combines
 * agreeing opposite occurrences into one directed contract edge and reports invalid bindings as problems.
 * Stored edge rows and graph indexes are rebuildable views of those values, never independent authoring state.
 * Schema evidence also records unfilled locations and collection membership needed for conflict tracking.
 */
internal object ResourceValueMapper {
    fun discover(resources: Map<ResourceId, AuthoringRecord>): List<LinkOccurrence> =
        resources.flatMap { (source, record) -> links(source, ValuePath.root, DataValue.RecordWrapper(record.payload)) }

    /**
     * The occurrences [discover] finds in [record] at or below [under]. A write at a location changes only what is at or
     * below it, so this walks that part alone instead of the whole record, whose size a long list makes grow.
     */
    fun discover(
        source: ResourceId,
        record: AuthoringRecord,
        under: ValuePath,
    ): List<LinkOccurrence> =
        when (val located = DataValue.RecordWrapper(record.payload).locate(under)) {
            is LocatedPortableValue.Value -> {
                links(source, under, located.value)
            }

            is LocatedPortableValue.Row -> {
                links(source, under.mapKey(), located.row.key) + links(source, under.mapValue(), located.row.value)
            }

            is LocatedPortableValue.Missing, is LocatedPortableValue.Invalid -> {
                emptyList()
            }
        }

    private fun links(
        source: ResourceId,
        at: ValuePath,
        value: DataValue,
    ): List<LinkOccurrence> =
        value
            .descendants()
            .mapNotNull { node ->
                val link = node.value as? DataValue.LinkWrapper ?: return@mapNotNull null
                val location = ValueLocation.of(source, at.append(node.path))
                LinkOccurrence(
                    id = LinkOccurrenceId(endpoint = link.endpoint, location = location),
                    source = source,
                    target = link.value.target,
                )
            }.toList()

    fun project(
        occurrences: Collection<LinkOccurrence>,
        resources: Map<ResourceId, AuthoringRecord>,
        contracts: List<RelationContract>,
        catalog: CheckedCatalog? = null,
    ): ProjectionResult {
        val structurallyValid = hashMapOf<ResourceId, Boolean>()
        val byEndpoint = contracts.byEndpoint()
        val byLocation = occurrences.associateBy { it.id.location }
        val judged =
            occurrences.sortedByKeyOnce(::occurrenceKey).map { occurrence ->
                judge(
                    occurrence = occurrence,
                    oppositeAt = { location, _ -> byLocation[location] },
                    resources = resources,
                    byEndpoint = byEndpoint,
                    catalog = catalog,
                    structurallyValid = { holder, record, checked ->
                        structurallyValid.getOrPut(holder) { record.validateStructure(holder, checked) == StructuralResult.VALID }
                    },
                )
            }
        return ProjectionResult(
            judged.mapNotNullTo(linkedSetOf()) { it.projection }.sortedByKeyOnce(::projectionKey),
            judged.mapNotNull { it.problem }.distinct(),
            judged.mapNotNull { it.fit }.distinct(),
        )
    }

    /**
     * Judges [occurrence] on its own, as [project] judges it among others: [resources] holds at least its two ends, and
     * [oppositeAt] gives the occurrence stored at a location with an endpoint, the one an opposite must be.
     */
    fun judgeLink(
        occurrence: LinkOccurrence,
        oppositeAt: (ValueLocation, EndpointId) -> LinkOccurrence?,
        resources: Map<ResourceId, AuthoringRecord>,
        contracts: List<RelationContract>,
        catalog: CheckedCatalog,
    ): LinkJudgement =
        judge(
            occurrence = occurrence,
            oppositeAt = oppositeAt,
            resources = resources,
            byEndpoint = contracts.byEndpoint(),
            catalog = catalog,
            structurallyValid = { holder, record, checked -> record.validateStructure(holder, checked) == StructuralResult.VALID },
        )

    private fun judge(
        occurrence: LinkOccurrence,
        oppositeAt: (ValueLocation, EndpointId) -> LinkOccurrence?,
        resources: Map<ResourceId, AuthoringRecord>,
        byEndpoint: Map<EndpointId, List<Pair<RelationContract, EndpointSlot>>>,
        catalog: CheckedCatalog?,
        structurallyValid: (ResourceId, AuthoringRecord, CheckedCatalog) -> Boolean,
    ): LinkJudgement {
        val candidates = byEndpoint[occurrence.id.endpoint].orEmpty()
        if (candidates.size != 1) {
            val code = if (candidates.isEmpty()) "unknown_endpoint" else "ambiguous_endpoint"
            return LinkJudgement(occurrence, problem = ValueProblem(location = occurrence.id.location, code = code))
        }
        if (occurrence.target.resource !in resources) {
            return LinkJudgement(occurrence, problem = ValueProblem(location = occurrence.id.location, code = "target_resource_missing"))
        }
        val (contract, slot) = candidates.single()
        val (sourceEndpoint, targetEndpoint) = contract.ends(slot)
        if (catalog != null) {
            endTypeProblem(
                occurrence,
                resources,
                sourceEndpoint,
                targetEndpoint,
                catalog,
            )?.let { return LinkJudgement(occurrence, problem = it) }
        }
        val fit = catalog?.let { slotFit(occurrence, resources, targetEndpoint, it, structurallyValid) }
        val expected = targetEndpoint.id
        val oppositeLocation = occurrence.target.opposite?.let { ValueLocation(resource = occurrence.target.resource, path = it) }
        val opposite = oppositeLocation?.let { oppositeAt(it, expected) }
        if (oppositeLocation != null && !opposite.answers(occurrence, expected)) {
            return LinkJudgement(
                occurrence,
                problem = ValueProblem(location = occurrence.id.location, code = "opposite_occurrence_mismatch"),
                fit = fit,
            )
        }
        return LinkJudgement(occurrence, projection = occurrence.projection(contract, slot, opposite), fit = fit)
    }

    /** The problem of a link whose source or target is not of its endpoints' resource types, or null when both are. */
    private fun endTypeProblem(
        occurrence: LinkOccurrence,
        resources: Map<ResourceId, AuthoringRecord>,
        sourceEndpoint: EndpointDefinition,
        targetEndpoint: EndpointDefinition,
        catalog: CheckedCatalog,
    ): ValueProblem? {
        val code =
            when {
                !resources.getValue(occurrence.source).matches(sourceEndpoint.resource.widest(), catalog) -> "source_resource_type_mismatch"

                !resources
                    .getValue(
                        occurrence.target.resource,
                    ).matches(targetEndpoint.resource.widest(), catalog) -> "target_resource_type_mismatch"

                else -> return null
            }
        return ValueProblem(location = occurrence.id.location, code = code)
    }

    /**
     * Whether the link fits its slot, a judgement against the holder's current schema; the link still projects. A link
     * where the holder's type has no slot or names another endpoint is the structure's misfit at its location. The slot
     * is found by walking only along the link's own path, so judging a few links of a big holder costs what their paths
     * hold, not what the whole holder holds.
     */
    private fun slotFit(
        occurrence: LinkOccurrence,
        resources: Map<ResourceId, AuthoringRecord>,
        targetEndpoint: EndpointDefinition,
        catalog: CheckedCatalog,
        structurallyValid: (ResourceId, AuthoringRecord, CheckedCatalog) -> Boolean,
    ): ValueProblem? {
        val sourceRecord = resources.getValue(occurrence.source)
        val declared = sourceRecord.linkSlotAt(occurrence.source, occurrence.id.location.path, catalog)
        val code =
            when {
                declared == null || declared.endpoint != occurrence.id.endpoint -> {
                    // A record whose structure fits but holds a link its schema has no slot for still does not fit.
                    if (structurallyValid(occurrence.source, sourceRecord, catalog)) "endpoint_location_not_declared" else return null
                }

                declared.containsCollection && targetEndpoint.cardinality != EndpointCardinality.MANY -> {
                    "endpoint_binding_cardinality_mismatch"
                }

                !resources.getValue(occurrence.target.resource).matches(declared.target, catalog) -> {
                    "binding_target_type_mismatch"
                }

                else -> {
                    return null
                }
            }
        return ValueProblem(location = occurrence.id.location, code = code)
    }

    fun declaredLocations(
        endpoint: EndpointId,
        resource: ResourceId,
        record: AuthoringRecord,
        catalog: CheckedCatalog,
    ): List<ValueLocation> = declaredEvidence(endpoint, resource, record, catalog).values

    fun declaredEvidence(
        endpoint: EndpointId,
        resource: ResourceId,
        record: AuthoringRecord,
        catalog: CheckedCatalog,
        capabilities: LinkSchemaCapabilities = LinkSchemaCapabilities(catalog),
    ): DeclaredLinkEvidence {
        val walk = LinkEvidenceWalk(endpoint, catalog, capabilities)
        val fields = record.resolvedFields(resource, catalog)
        fields.forEach { field ->
            walk.collect(
                declared = field.type,
                value = record.field(field.key) ?: DataValue.UNFILLED,
                path = ValuePath.root.field(field.key),
            )
        }
        val (values, memberships, forms) = Triple(walk.values, walk.memberships, walk.forms)
        return DeclaredLinkEvidence(
            values = values.sortedBy(ValuePath.serializer::toJsonCode).map { ValueLocation.of(resource, it) },
            memberships = memberships.sortedBy(ValuePath.serializer::toJsonCode).map { ValueLocation.of(resource, it) },
            forms = forms.sortedBy(ValuePath.serializer::toJsonCode).map { ValueLocation.of(resource, it) },
        )
    }

    fun counterpartBinding(
        endpoint: EndpointId,
        resource: ResourceId,
        record: AuthoringRecord,
        catalog: CheckedCatalog,
    ): CounterpartBinding {
        val slots = record.linkSlots(resource, catalog).filter { it.endpoint == endpoint }
        val directCollections = slots.mapNotNull(LinkSchemaSlot::directCollection).distinct()
        val scalarLocations = slots.filterNot(LinkSchemaSlot::containsCollection).mapNotNull(LinkSchemaSlot::location).distinct()
        val choices =
            buildList {
                directCollections.forEach { add(CounterpartBinding.Collection(ValueLocation.of(resource, it))) }
                scalarLocations.forEach { add(CounterpartBinding.Scalar(ValueLocation.of(resource, it))) }
            }.distinct()
        return when (choices.size) {
            0 -> if (slots.isEmpty()) CounterpartBinding.Missing else CounterpartBinding.ExplicitChoice
            1 -> choices.single()
            else -> CounterpartBinding.ExplicitChoice
        }
    }

    fun expectedTarget(
        occurrence: LinkOccurrence,
        record: AuthoringRecord,
        catalog: CheckedCatalog,
    ): ResourceMatch? =
        record
            .linkSlots(occurrence.source, catalog)
            .singleOrNull { it.location == occurrence.id.location.path && it.endpoint == occurrence.id.endpoint }
            ?.target
}

private data class LinkSchemaSlot(
    val endpoint: EndpointId,
    val target: ResourceMatch,
    val location: ValuePath?,
    val containsCollection: Boolean,
    val directCollection: ValuePath?,
)

private fun AuthoringRecord.linkSlots(
    owner: ResourceId,
    catalog: CheckedCatalog,
): List<LinkSchemaSlot> {
    val walk = LinkSlotWalk(catalog)
    resolvedFields(owner, catalog).forEach { field ->
        walk.collect(
            declared = field.type,
            value = this.field(field.key) ?: DataValue.UNFILLED,
            path = ValuePath.root.field(field.key),
            containsCollection = false,
            directCollection = null,
        )
    }
    return walk.slots.distinct()
}

/** The slot this record's schema declares at [path], found by walking only along it, or null when none or several do. */
private fun AuthoringRecord.linkSlotAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): LinkSchemaSlot? {
    val first = path.segments.firstOrNull() ?: return null
    val field =
        resolvedFields(owner, catalog).firstOrNull {
            ValuePath.root
                .field(it.key)
                .segments
                .single() == first
        } ?: return null
    return LinkSlotPathWalk(
        path.segments,
        catalog,
    ).along(field.type, this.field(field.key) ?: DataValue.UNFILLED, ValuePath.root.field(field.key))
}

/** Follows [toward] through a record's value to the one link slot at its end. */
private class LinkSlotPathWalk(
    private val toward: List<PathSegment>,
    private val catalog: CheckedCatalog,
) {
    /**
     * The slot [declared] declares at the end of [toward], found by following [toward] from [path] through [value]: one
     * field of a record, one item of a list or set, one key or value of a map, never the rest of them.
     */
    fun along(
        declared: TypeUse,
        value: DataValue,
        path: ValuePath,
        containsCollection: Boolean = false,
        directCollection: ValuePath? = null,
    ): LinkSchemaSlot? {
        if (value == DataValue.NULL) return null
        val nonNull = (if (declared is TypeUse.NullableWrapper) declared.value.value else declared).storedUse
        val named = value as? DataValue.NamedWrapper
        // As in LinkSlotWalk, a stored value declares the slots of its own type.
        val resolved = catalog.resolve(named?.actualType?.use ?: nonNull) as? Resolution.Ready ?: return null
        val payload = named?.payload ?: value
        val representation = resolved.value.schema.representation
        if (path.segments.size == toward.size) {
            val link = (representation as? ResolvedRepresentation.LinkWrapper)?.value ?: return null
            return LinkSchemaSlot(link.endpoint, link.target, path, containsCollection, directCollection)
        }
        return when (representation) {
            is ResolvedRepresentation.RecordWrapper -> field(representation, payload, path, containsCollection, directCollection)
            is ResolvedRepresentation.SequenceWrapper -> item(representation, payload, path)
            is ResolvedRepresentation.MappingWrapper -> row(representation, payload, path)
            else -> null
        }
    }

    private fun field(
        record: ResolvedRepresentation.RecordWrapper,
        payload: DataValue,
        path: ValuePath,
        containsCollection: Boolean,
        directCollection: ValuePath?,
    ): LinkSchemaSlot? {
        val name = (toward[path.segments.size] as? PathSegment.FieldWrapper)?.value?.name ?: return null
        val field = record.value.fields.firstOrNull { it.key == name } ?: return null
        val record = payload as? DataValue.RecordWrapper ?: return null
        return along(field.type, record.field(name) ?: DataValue.UNFILLED, path.field(name), containsCollection, directCollection)
    }

    private fun item(
        sequence: ResolvedRepresentation.SequenceWrapper,
        payload: DataValue,
        path: ValuePath,
    ): LinkSchemaSlot? {
        val id = (toward[path.segments.size] as? PathSegment.ItemWrapper)?.value?.id ?: return null
        val items =
            when (payload) {
                is DataValue.ListValueWrapper -> payload.items
                is DataValue.SetValueWrapper -> payload.items
                else -> emptyList()
            }
        val item = items.firstOrNull { it.id == id } ?: return null
        val direct =
            (catalog.resolve(sequence.value.item) as? Resolution.Ready)?.value?.schema?.representation is ResolvedRepresentation.LinkWrapper
        return along(sequence.value.item, item.value, path.item(id), containsCollection = true, directCollection = path.takeIf { direct })
    }

    private fun row(
        mapping: ResolvedRepresentation.MappingWrapper,
        payload: DataValue,
        path: ValuePath,
    ): LinkSchemaSlot? {
        val depth = path.segments.size
        val id = (toward[depth] as? PathSegment.ItemWrapper)?.value?.id ?: return null
        val row = (payload as? DataValue.MapValueWrapper)?.rows?.firstOrNull { it.id == id } ?: return null
        return when (toward.getOrNull(depth + 1)) {
            PathSegment.MAP_KEY -> along(mapping.value.key, row.key, path.item(id).mapKey(), containsCollection = true)
            PathSegment.MAP_VALUE -> along(mapping.value.value, row.value, path.item(id).mapValue(), containsCollection = true)
            else -> null
        }
    }
}

private fun AuthoringRecord.resolvedFields(
    owner: ResourceId,
    catalog: CheckedCatalog,
) = (catalog.typeOf(owner, configuration) as? Resolution.Ready)?.value?.knownFields.orEmpty()

/**
 * Walks values for where they link to [endpoint], reading types through [catalog] and [capabilities]: the paths
 * holding such a link ([values]), the collections whose items can ([memberships]), and every form that can hold one
 * ([forms]).
 */
private class LinkEvidenceWalk(
    private val endpoint: EndpointId,
    private val catalog: CheckedCatalog,
    private val capabilities: LinkSchemaCapabilities,
) {
    val values = linkedSetOf<ValuePath>()
    val memberships = linkedSetOf<ValuePath>()
    val forms = linkedSetOf<ValuePath>()

    fun collect(
        declared: TypeUse,
        value: DataValue,
        path: ValuePath,
    ) {
        val nonNull = (if (declared is TypeUse.NullableWrapper) declared.value.value else declared).storedUse
        if (declared is TypeUse.NullableWrapper && value == DataValue.NULL) {
            if (capabilities.contains(nonNull, endpoint)) forms += path
            return
        }
        val named = value as? DataValue.NamedWrapper
        val effective = named?.actualType?.use ?: nonNull
        if (named != null && !catalog.isReadableAs(named.actualType.use, nonNull)) {
            if (capabilities.contains(nonNull, endpoint)) forms += path
            return
        }
        val resolved = catalog.resolve(effective) as? Resolution.Ready ?: return
        val payload = named?.payload ?: value
        when (val representation = resolved.value.schema.representation) {
            is ResolvedRepresentation.LinkWrapper -> {
                if (representation.value.endpoint == endpoint) values += path
            }

            is ResolvedRepresentation.RecordWrapper -> {
                if (!capabilities.contains(effective, endpoint)) return
                forms += path
                val record = payload as? DataValue.RecordWrapper ?: return
                representation.value.fields.forEach { field ->
                    collect(
                        field.type,
                        record.field(field.key) ?: DataValue.UNFILLED,
                        path.field(field.key),
                    )
                }
            }

            is ResolvedRepresentation.SequenceWrapper -> {
                if (!capabilities.contains(representation.value.item, endpoint)) return
                forms += path
                memberships += path
                val items =
                    when (payload) {
                        is DataValue.ListValueWrapper -> payload.items
                        is DataValue.SetValueWrapper -> payload.items
                        else -> emptyList()
                    }
                items.forEach { item ->
                    collect(
                        representation.value.item,
                        item.value,
                        path.item(item.id),
                    )
                }
            }

            is ResolvedRepresentation.MappingWrapper -> {
                val keyContains = capabilities.contains(representation.value.key, endpoint)
                val valueContains = capabilities.contains(representation.value.value, endpoint)
                if (!keyContains && !valueContains) return
                forms += path
                memberships += path
                val mapping = payload as? DataValue.MapValueWrapper ?: return
                mapping.rows.forEach { row ->
                    if (keyContains) {
                        collect(
                            representation.value.key,
                            row.key,
                            path.item(row.id).mapKey(),
                        )
                    }
                    if (valueContains) {
                        collect(
                            representation.value.value,
                            row.value,
                            path.item(row.id).mapValue(),
                        )
                    }
                }
            }

            else -> {}
        }
    }
}

private const val MAX_SCHEMA_CAPABILITY_DEPTH = 64

/** Walks values for the link slots their types declare, reading types through [catalog], into [slots]. */
private class LinkSlotWalk(
    private val catalog: CheckedCatalog,
) {
    val slots = mutableListOf<LinkSchemaSlot>()

    fun collect(
        declared: TypeUse,
        value: DataValue,
        path: ValuePath,
        containsCollection: Boolean,
        directCollection: ValuePath?,
    ) {
        val nonNull = (if (declared is TypeUse.NullableWrapper) declared.value.value else declared).storedUse
        if (value == DataValue.NULL) return
        val named = value as? DataValue.NamedWrapper
        // A stored value declares the slots of its own type, also where its position now declares another: whether the
        // value still fits there is judged on the value, and the links it holds keep their slots while it is kept.
        val effective = named?.actualType?.use ?: nonNull
        val resolved = catalog.resolve(effective) as? Resolution.Ready ?: return
        val payload = named?.payload ?: value
        when (val representation = resolved.value.schema.representation) {
            is ResolvedRepresentation.LinkWrapper -> {
                slots +=
                    LinkSchemaSlot(
                        endpoint = representation.value.endpoint,
                        target = representation.value.target,
                        location = path,
                        containsCollection = containsCollection,
                        directCollection = directCollection,
                    )
            }

            is ResolvedRepresentation.RecordWrapper -> {
                val record = payload as? DataValue.RecordWrapper ?: return
                representation.value.fields.forEach { field ->
                    val child = record.field(field.key) ?: DataValue.UNFILLED
                    collect(
                        field.type,
                        child,
                        path.field(field.key),
                        containsCollection,
                        directCollection,
                    )
                }
            }

            is ResolvedRepresentation.SequenceWrapper -> {
                val items =
                    when (payload) {
                        is DataValue.ListValueWrapper -> payload.items
                        is DataValue.SetValueWrapper -> payload.items
                        else -> emptyList()
                    }
                val itemRepresentation = catalog.resolve(representation.value.item) as? Resolution.Ready
                val directLink =
                    itemRepresentation?.value?.schema?.representation
                        as? ResolvedRepresentation.LinkWrapper
                if (directLink != null) {
                    val link = directLink
                    slots += LinkSchemaSlot(link.value.endpoint, link.value.target, null, true, path)
                }
                items.forEach { item ->
                    collect(
                        representation.value.item,
                        item.value,
                        path.item(item.id),
                        containsCollection = true,
                        directCollection = path.takeIf { directLink != null },
                    )
                }
            }

            is ResolvedRepresentation.MappingWrapper -> {
                val mapping = payload as? DataValue.MapValueWrapper ?: return
                mapping.rows.forEach { row ->
                    collect(
                        representation.value.key,
                        row.key,
                        path.item(row.id).mapKey(),
                        containsCollection = true,
                        directCollection = null,
                    )
                    collect(
                        representation.value.value,
                        row.value,
                        path.item(row.id).mapValue(),
                        containsCollection = true,
                        directCollection = null,
                    )
                }
            }

            else -> {
            }
        }
    }
}

/** Whether the creator's choices fit [match]; which resources a slot accepts asks this, never what binds compute. */
private fun AuthoringRecord.matches(
    match: ResourceMatch,
    catalog: CheckedCatalog,
): Boolean = catalog.fits(configuration, match, owner = null) == Fit.YES

private fun occurrenceKey(value: LinkOccurrence): String =
    "${value.id.endpoint.value}:${value.source.value}:${ValuePath.serializer.toJsonCode(
        value.id.location.path,
    )}:${value.target.resource.value}"

/** The fit problems of these judgements, each once, in the order a projection of their links lists them. */
internal fun Collection<LinkJudgement>.fitInOrder(): List<ValueProblem> =
    filter { it.fit != null }.sortedByKeyOnce { occurrenceKey(it.occurrence) }.mapNotNull { it.fit }.distinct()

/** Sorts by [key] built once per element; the keys serialize paths, which costs too much to repeat on every comparison. */
internal fun <T> Iterable<T>.sortedByKeyOnce(key: (T) -> String): List<T> = map { key(it) to it }.sortedBy { it.first }.map { it.second }

internal fun projectionKey(value: LinkProjection): String =
    "${value.contract.value}:${value.first.value}:${value.second.value}:" +
        "${value.firstLocation?.let(ValuePath.serializer::toJsonCode)}:${value.secondLocation?.let(ValuePath.serializer::toJsonCode)}"

/** Whether this occurrence is the opposite [occurrence] names: at the [expected] endpoint, pointing back at it. */
private fun LinkOccurrence?.answers(
    occurrence: LinkOccurrence,
    expected: EndpointId,
): Boolean =
    this != null && id.endpoint == expected && target.resource == occurrence.source && target.opposite == occurrence.id.location.path

/** The link this occurrence at the [slot] end of [contract] projects, with [opposite] as its other end when it has one. */
private fun LinkOccurrence.projection(
    contract: RelationContract,
    slot: EndpointSlot,
    opposite: LinkOccurrence?,
): LinkProjection =
    if (slot == EndpointSlot.FIRST) {
        LinkProjection(
            contract = contract.id,
            first = source,
            second = target.resource,
            firstLocation = id.location.path,
            secondLocation = opposite?.id?.location?.path,
        )
    } else {
        LinkProjection(
            contract = contract.id,
            first = target.resource,
            second = source,
            firstLocation = opposite?.id?.location?.path,
            secondLocation = id.location.path,
        )
    }

/** The endpoint of this relation an occurrence at [slot] holds, and the one it points at. */
private fun RelationContract.ends(slot: EndpointSlot): Pair<EndpointDefinition, EndpointDefinition> =
    if (slot == EndpointSlot.FIRST) first to second else second to first
