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
import skirout.editor.v1.type_catalog.LinkResolvedRepresentation
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ResolvedField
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
     * Judges [occurrence] on its own, as [project] judges it among others: [resources] holds at least its two ends,
     * [oppositeAt] gives the occurrence stored at a location with an endpoint, the one an opposite must be, and
     * [structurallyValid] says whether a holder's structure fits, asked only for a link its holder's type has no slot for.
     */
    fun judgeLink(
        occurrence: LinkOccurrence,
        oppositeAt: (ValueLocation, EndpointId) -> LinkOccurrence?,
        resources: Map<ResourceId, AuthoringRecord>,
        contracts: List<RelationContract>,
        catalog: CheckedCatalog,
        structurallyValid: (ResourceId) -> Boolean,
    ): LinkJudgement =
        judge(
            occurrence = occurrence,
            oppositeAt = oppositeAt,
            resources = resources,
            byEndpoint = contracts.byEndpoint(),
            catalog = catalog,
            structurallyValid = { holder, _, _ -> structurallyValid(holder) },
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
            .linkSlotAt(occurrence.source, occurrence.id.location.path, catalog)
            ?.takeIf { it.endpoint == occurrence.id.endpoint }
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
    val slots = mutableListOf<LinkSchemaSlot>()
    resolvedFields(owner, catalog).forEach { field ->
        catalog.slotsBelow(SlotStep(field.type, this.field(field.key) ?: DataValue.UNFILLED, ValuePath.root.field(field.key)), slots)
    }
    return slots.distinct()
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
    return catalog.slotAlong(
        SlotStep(field.type, this.field(field.key) ?: DataValue.UNFILLED, ValuePath.root.field(field.key)),
        path.segments,
    )
}

/** One value a link slot walk reaches: the type its position declares, where it sits, and what holds it above. */
private data class SlotStep(
    val declared: TypeUse,
    val value: DataValue,
    val path: ValuePath,
    val containsCollection: Boolean = false,
    val directCollection: ValuePath? = null,
)

/** What a value on a link slot walk declares: the link slot it is, or the values one level below it. */
private sealed interface SlotNode {
    data class Link(
        val slot: LinkSchemaSlot,
    ) : SlotNode

    /** A record, collection or map: the values below it, and the slot of a collection whose items are links. */
    sealed class Branch(
        val collection: LinkSchemaSlot? = null,
    ) : SlotNode {
        /** Every value one level below, produced as it is asked for. */
        abstract val children: Sequence<SlotStep>

        /**
         * The one value one level below on the way to [toward], found by its field name or item id alone. A lookup
         * scans the sibling names or ids and builds a step only for the one it returns, never [children].
         */
        abstract fun toward(toward: List<PathSegment>): SlotStep?
    }

    /** The fields of [record] below [step], each declared by [schema]. */
    class Fields(
        private val step: SlotStep,
        private val schema: ResolvedRepresentation.RecordWrapper,
        private val record: DataValue.RecordWrapper,
    ) : Branch() {
        override val children get() =
            schema.value.fields
                .asSequence()
                .map(::child)

        override fun toward(toward: List<PathSegment>): SlotStep? {
            val name = (toward.getOrNull(step.path.segments.size) as? PathSegment.FieldWrapper)?.value?.name ?: return null
            return schema.value.fields
                .firstOrNull { it.key == name }
                ?.let(::child)
        }

        private fun child(field: ResolvedField) =
            SlotStep(
                field.type,
                record.field(field.key) ?: DataValue.UNFILLED,
                step.path.field(field.key),
                step.containsCollection,
                step.directCollection,
            )
    }

    /** The [items] of a list or set below [step], each declared as [item]; [direct] when the items are links. */
    class Items(
        private val step: SlotStep,
        private val item: TypeUse,
        private val items: List<ListItem>,
        private val direct: LinkResolvedRepresentation?,
    ) : Branch(direct?.let { LinkSchemaSlot(it.endpoint, it.target, null, true, step.path) }) {
        override val children get() = items.asSequence().map(::child)

        override fun toward(toward: List<PathSegment>): SlotStep? {
            val id = (toward.getOrNull(step.path.segments.size) as? PathSegment.ItemWrapper)?.value?.id ?: return null
            return items.firstOrNull { it.id == id }?.let(::child)
        }

        private fun child(entry: ListItem) =
            SlotStep(item, entry.value, step.path.item(entry.id), true, step.path.takeIf { direct != null })
    }

    /** The key and value of every row of [mapping] below [step], declared by [schema]. */
    class Rows(
        private val step: SlotStep,
        private val schema: ResolvedRepresentation.MappingWrapper,
        private val mapping: DataValue.MapValueWrapper,
    ) : Branch() {
        override val children get() = mapping.rows.asSequence().flatMap { sequenceOf(key(it), value(it)) }

        override fun toward(toward: List<PathSegment>): SlotStep? {
            val depth = step.path.segments.size
            val id = (toward.getOrNull(depth) as? PathSegment.ItemWrapper)?.value?.id ?: return null
            val row = mapping.rows.firstOrNull { it.id == id } ?: return null
            return when (toward.getOrNull(depth + 1)) {
                PathSegment.MAP_KEY -> key(row)
                PathSegment.MAP_VALUE -> value(row)
                else -> null
            }
        }

        private fun key(row: MapRow) = SlotStep(schema.value.key, row.key, step.path.item(row.id).mapKey(), true)

        private fun value(row: MapRow) = SlotStep(schema.value.value, row.value, step.path.item(row.id).mapValue(), true)
    }
}

/**
 * The representation and payload of [step]'s value as stored, or null for a null value or an unresolved type. A stored
 * value declares the slots of its own type, also where its position now declares another: whether the value still
 * fits there is judged on the value, and the links it holds keep their slots while it is kept.
 */
private fun CheckedCatalog.stored(step: SlotStep): Pair<ResolvedRepresentation, DataValue>? {
    if (step.value == DataValue.NULL) return null
    val declared = step.declared
    val nonNull = (if (declared is TypeUse.NullableWrapper) declared.value.value else declared).storedUse
    val named = step.value as? DataValue.NamedWrapper
    val resolved = resolve(named?.actualType?.use ?: nonNull) as? Resolution.Ready ?: return null
    return resolved.value.schema.representation to (named?.payload ?: step.value)
}

/**
 * What [step]'s value declares under this catalog, or null where [stored] finds nothing or the value is a leaf. Its
 * children are produced as they are asked for, so a walk along one path resolves nothing beside it.
 */
private fun CheckedCatalog.slotNode(step: SlotStep): SlotNode? {
    val (representation, payload) = stored(step) ?: return null
    return when (representation) {
        is ResolvedRepresentation.LinkWrapper -> {
            val link = representation.value
            SlotNode.Link(LinkSchemaSlot(link.endpoint, link.target, step.path, step.containsCollection, step.directCollection))
        }

        is ResolvedRepresentation.RecordWrapper -> {
            SlotNode.Fields(step, representation, payload as? DataValue.RecordWrapper ?: return null)
        }

        is ResolvedRepresentation.SequenceWrapper -> {
            val item = representation.value.item
            val direct = ((resolve(item) as? Resolution.Ready)?.value?.schema?.representation as? ResolvedRepresentation.LinkWrapper)?.value
            SlotNode.Items(step, item, payload.collectionItems(), direct)
        }

        is ResolvedRepresentation.MappingWrapper -> {
            SlotNode.Rows(step, representation, payload as? DataValue.MapValueWrapper ?: return null)
        }

        else -> {
            null
        }
    }
}

/** The items of a list or set value, or none for any other value. */
private fun DataValue.collectionItems(): List<ListItem> =
    when (this) {
        is DataValue.ListValueWrapper -> items
        is DataValue.SetValueWrapper -> items
        else -> emptyList()
    }

/** Every link slot at or below [step], read under this catalog, added to [into]. */
private fun CheckedCatalog.slotsBelow(
    step: SlotStep,
    into: MutableList<LinkSchemaSlot>,
) {
    when (val node = slotNode(step)) {
        is SlotNode.Link -> {
            into += node.slot
        }

        is SlotNode.Branch -> {
            node.collection?.let(into::add)
            node.children.forEach { slotsBelow(it, into) }
        }

        null -> {}
    }
}

/**
 * The one link slot at the end of [toward], found by following it from [step]: one field of a record, one item of a
 * list or set, one key or value of a map, never the rest of them.
 */
private fun CheckedCatalog.slotAlong(
    step: SlotStep,
    toward: List<PathSegment>,
): LinkSchemaSlot? {
    val node = slotNode(step) ?: return null
    if (step.path.segments.size == toward.size) return (node as? SlotNode.Link)?.slot
    val branch = node as? SlotNode.Branch ?: return null
    return slotAlong(branch.toward(toward) ?: return null, toward)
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
