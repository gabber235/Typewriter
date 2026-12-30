package com.typewritermc.authoring.edit

import com.typewritermc.authoring.LocatedPortableValue
import com.typewritermc.authoring.Opened
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.Standing
import com.typewritermc.authoring.append
import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.expected
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldPositions
import com.typewritermc.authoring.id
import com.typewritermc.authoring.item
import com.typewritermc.authoring.locate
import com.typewritermc.authoring.mapKey
import com.typewritermc.authoring.mapValue
import com.typewritermc.authoring.of
import com.typewritermc.authoring.open
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.record
import com.typewritermc.authoring.root
import com.typewritermc.authoring.rootPosition
import com.typewritermc.formula.books.LinkEnd
import com.typewritermc.formula.books.endOf
import com.typewritermc.formula.books.isA
import com.typewritermc.formula.chain.outlet
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.PageElements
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
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.LinkResolvedRepresentation
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.ConcurrentHashMap

data class StoredDeclaredEdge(
    val physicalId: String,
    val relation: RelationId,
    val source: ResourceId,
    val target: ResourceId,
    val sourceLocation: ValuePath?,
    val targetLocation: ValuePath?,
)

/**
 * What the catalog says about one stored link: what it projects to, or the hard problem that keeps it from projecting,
 * and whether it fits its holder's current schema, which a link that projects can also fail.
 */
data class LinkJudgement(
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

data class DeclaredLinkEvidence(
    val values: List<ValueLocation>,
    val memberships: List<ValueLocation>,
    val forms: List<ValueLocation>,
)

class LinkSchemaCapabilities(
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

sealed interface CounterpartBinding {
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
object ResourceValueMapper {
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

    /**
     * Judges [occurrence] on its own: [resources] holds at least its two ends and the inlets and uses between them,
     * and [oppositeAt] gives the occurrence stored at a location with an endpoint, the one an opposite must be.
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
        )

    private fun judge(
        occurrence: LinkOccurrence,
        oppositeAt: (ValueLocation, EndpointId) -> LinkOccurrence?,
        resources: Map<ResourceId, AuthoringRecord>,
        byEndpoint: Map<EndpointId, List<Pair<RelationContract, EndpointSlot>>>,
        catalog: CheckedCatalog?,
    ): LinkJudgement {
        val candidates = byEndpoint[occurrence.id.endpoint].orEmpty()
        val end = catalog?.endOf(occurrence.target, resources::get)
        nowhere(occurrence, candidates.size, resources, end)?.let { code ->
            return LinkJudgement(occurrence, problem = ValueProblem(location = occurrence.id.location, code = code))
        }
        val (contract, slot) = candidates.single()
        val (sourceEndpoint, targetEndpoint) = contract.ends(slot)
        if (catalog != null && end != null) {
            endTypeProblem(
                occurrence,
                resources,
                end,
                sourceEndpoint,
                targetEndpoint,
                catalog,
            )?.let { return LinkJudgement(occurrence, problem = it) }
        }
        val fit = if (catalog == null || end == null) null else slotFit(occurrence, resources, end, targetEndpoint, catalog)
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

    /** Why a link leads nowhere, whatever it leads to: its endpoint, its target or the inlet it goes through is not there. */
    private fun nowhere(
        occurrence: LinkOccurrence,
        relations: Int,
        resources: Map<ResourceId, AuthoringRecord>,
        end: LinkEnd?,
    ): String? =
        when {
            relations == 0 -> "unknown_endpoint"
            relations > 1 -> "ambiguous_endpoint"
            occurrence.target.resource !in resources -> "target_resource_missing"
            else -> (end as? LinkEnd.Broken)?.code
        }

    /** The problem of a link whose source or target is not of its endpoints' resource types, or null when both are. */
    private fun endTypeProblem(
        occurrence: LinkOccurrence,
        resources: Map<ResourceId, AuthoringRecord>,
        end: LinkEnd,
        sourceEndpoint: EndpointDefinition,
        targetEndpoint: EndpointDefinition,
        catalog: CheckedCatalog,
    ): ValueProblem? {
        val code =
            when {
                !occurrence.isBehindOutlet(resources, catalog) &&
                    !resources.getValue(occurrence.source).matches(sourceEndpoint.resource.widest(), catalog) -> {
                    "source_resource_type_mismatch"
                }

                end is LinkEnd.At && !end.record.matches(targetEndpoint.resource.widest(), catalog) -> {
                    "target_resource_type_mismatch"
                }

                else -> {
                    return null
                }
            }
        return ValueProblem(location = occurrence.id.location, code = code)
    }

    /** Whether a use of a book stores this link for one of the outlets in it, so that what leads into that outlet holds it. */
    private fun LinkOccurrence.isBehindOutlet(
        resources: Map<ResourceId, AuthoringRecord>,
        catalog: CheckedCatalog,
    ): Boolean = id.location.path.outlet != null && resources.getValue(source).isA(BookUseDefinition.id, catalog)

    /**
     * Whether the link fits its slot, a judgement against the holder's current schema; the link still projects. A link
     * where the holder's type has no slot or names another endpoint is the structure's misfit at its location. The slot
     * is found by walking only along the link's own path, so judging a few links of a big holder costs what their paths
     * hold, not what the whole holder holds.
     */
    private fun slotFit(
        occurrence: LinkOccurrence,
        resources: Map<ResourceId, AuthoringRecord>,
        end: LinkEnd,
        targetEndpoint: EndpointDefinition,
        catalog: CheckedCatalog,
    ): ValueProblem? {
        val declared = resources.getValue(occurrence.source).linkSlotAt(occurrence.source, occurrence.id.location.path, catalog)
        val code =
            when {
                declared == null || declared.endpoint != occurrence.id.endpoint -> {
                    // The shape check reports a link where the holder's type has no slot for it.
                    return null
                }

                declared.containsCollection && targetEndpoint.cardinality != EndpointCardinality.MANY -> {
                    "endpoint_binding_cardinality_mismatch"
                }

                end is LinkEnd.At && !end.record.matches(declared.target, catalog) && !end.isUseOn(targetEndpoint, catalog) -> {
                    "binding_target_type_mismatch"
                }

                else -> {
                    return null
                }
            }
        return ValueProblem(location = occurrence.id.location, code = code)
    }

    /**
     * Whether this is the use of a book as the element of a page, at the end [endpoint] of the link that says so. What a page
     * type holds follows from the types it names, but where a use can stand follows from the inlets and outlets of its book.
     */
    private fun LinkEnd.At.isUseOn(
        endpoint: EndpointDefinition,
        catalog: CheckedCatalog,
    ): Boolean = endpoint.id == PageElements.contract.second.id && record.isA(BookUseDefinition.id, catalog)

    /** The slot a link at [path] of [record] fills, stored there yet or not; null where its type declares no link. */
    fun linkSlot(
        owner: ResourceId,
        record: AuthoringRecord,
        path: ValuePath,
        catalog: CheckedCatalog,
    ): LinkSlot? = record.linkSlotAt(owner, path, catalog)?.let { LinkSlot(it.endpoint, it.target) }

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
        record.fieldPositions(resource, catalog).forEach(walk::collect)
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

/** The [endpoint] a link in one slot belongs to, and the [target] the slot accepts. */
data class LinkSlot(
    val endpoint: EndpointId,
    val target: ResourceMatch,
)

/**
 * A link slot this record's schema declares: its [endpoint] and [target], where it sits ([location], null for the
 * items of a collection of links), whether a collection holds it, and the collection of links it is an item of.
 */
private data class LinkSchemaSlot(
    val endpoint: EndpointId,
    val target: ResourceMatch,
    val location: ValuePath?,
    val containsCollection: Boolean,
    val directCollection: ValuePath?,
)

/**
 * Every link slot this record's schema declares, in pre order over its stored values. A slot walk goes below a value
 * whose own type no longer fits its position: the links such a kept value holds keep their slots while it is kept.
 */
private fun AuthoringRecord.linkSlots(
    owner: ResourceId,
    catalog: CheckedCatalog,
): List<LinkSchemaSlot> {
    val slots = mutableListOf<LinkSchemaSlot>()
    fieldPositions(owner, catalog).forEach { catalog.slotsBelow(it, containsCollection = false, directCollection = null, into = slots) }
    return slots.distinct()
}

/**
 * Every link slot at or below [position], added to [into]. A link type is a slot also where nothing or something of
 * another form is stored, and a list of links is a collection slot while it is empty; a null declares none.
 */
private fun CheckedCatalog.slotsBelow(
    position: Position,
    containsCollection: Boolean,
    directCollection: ValuePath?,
    into: MutableList<LinkSchemaSlot>,
) {
    val opened = open(position)
    if (opened is Opened.Null) return
    val path = position.at.path
    when (val shape = opened.shape) {
        is ResolvedRepresentation.LinkWrapper -> {
            into += LinkSchemaSlot(shape.value.endpoint, shape.value.target, path, containsCollection, directCollection)
        }

        is ResolvedRepresentation.SequenceWrapper -> {
            val direct = linkOf(shape.value.item)
            direct?.let { into += LinkSchemaSlot(it.endpoint, it.target, null, true, path) }
            (opened as? Opened.Items)?.children?.forEach { slotsBelow(it, true, path.takeIf { direct != null }, into) }
        }

        is ResolvedRepresentation.MappingWrapper -> {
            (opened as? Opened.Mapping)?.children?.forEach { slotsBelow(it, true, null, into) }
        }

        is ResolvedRepresentation.RecordWrapper -> {
            (opened as? Opened.Record)?.children?.forEach { slotsBelow(it, containsCollection, directCollection, into) }
        }

        else -> {}
    }
}

/** The link [use] is, or null when it is no link. */
private fun CheckedCatalog.linkOf(use: TypeUse): LinkResolvedRepresentation? =
    ((resolve(use) as? Resolution.Ready)?.value?.schema?.representation as? ResolvedRepresentation.LinkWrapper)?.value

/**
 * The slot this record's schema declares at [path], found by following [Opened.toward] along it: one field of a
 * record, one item of a list or set, one key or value of a map, never the rest of them. The slot follows the declared
 * shape where nothing is stored yet, so a new item of a collection of links has its slot. Null when no link type is
 * declared there.
 */
private fun AuthoringRecord.linkSlotAt(
    owner: ResourceId,
    path: ValuePath,
    catalog: CheckedCatalog,
): LinkSchemaSlot? {
    var position = rootPosition(owner, path, catalog) ?: return null
    var containsCollection = false
    while (true) {
        val opened = catalog.open(position)
        if (position.at.path.segments.size == path.segments.size) {
            val link = (opened.shape as? ResolvedRepresentation.LinkWrapper)?.value ?: return null
            return LinkSchemaSlot(link.endpoint, link.target, path, containsCollection, null)
        }
        val shape = opened.shape
        if (shape is ResolvedRepresentation.SequenceWrapper || shape is ResolvedRepresentation.MappingWrapper) containsCollection = true
        position = opened.toward(path) ?: return null
    }
}

/**
 * Walks values for where they link to [endpoint], reading types through [catalog] and [capabilities]: the paths
 * holding such a link ([values]), the collections whose items can ([memberships]), and every form that can hold one
 * ([forms]). It goes only below types that can hold such a link, and not below a value whose own type its position
 * cannot read: that value is a form, since replacing it can bring such a link, but what it holds is no binding.
 */
private class LinkEvidenceWalk(
    private val endpoint: EndpointId,
    private val catalog: CheckedCatalog,
    private val capabilities: LinkSchemaCapabilities,
) {
    val values = linkedSetOf<ValuePath>()
    val memberships = linkedSetOf<ValuePath>()
    val forms = linkedSetOf<ValuePath>()

    fun collect(position: Position) {
        val opened = catalog.open(position)
        val path = position.at.path
        val standing = opened.standing
        if ((opened is Opened.Null && standing == Standing.Fits) || standing is Standing.Foreign) {
            if (capabilities.contains(position.declared.expected, endpoint)) forms += path
            return
        }
        when (val shape = opened.shape) {
            is ResolvedRepresentation.LinkWrapper -> {
                if (shape.value.endpoint == endpoint) values += path
            }

            is ResolvedRepresentation.RecordWrapper -> {
                if (!capabilities.contains(position.actual.expected, endpoint)) return
                forms += path
                (opened as? Opened.Record)?.children?.forEach(::collect)
            }

            is ResolvedRepresentation.SequenceWrapper -> {
                if (!capabilities.contains(shape.value.item, endpoint)) return
                forms += path
                memberships += path
                (opened as? Opened.Items)?.children?.forEach(::collect)
            }

            is ResolvedRepresentation.MappingWrapper -> {
                val keyContains = capabilities.contains(shape.value.key, endpoint)
                val valueContains = capabilities.contains(shape.value.value, endpoint)
                if (!keyContains && !valueContains) return
                forms += path
                memberships += path
                val mapping = opened as? Opened.Mapping ?: return
                mapping.rows.forEach { row ->
                    if (keyContains) collect(mapping.key(row))
                    if (valueContains) collect(mapping.value(row))
                }
            }

            else -> {}
        }
    }
}

private const val MAX_SCHEMA_CAPABILITY_DEPTH = 64

/** Whether the creator's choices fit [match]; which resources a slot accepts asks this, never what binds compute. */
fun AuthoringRecord.matches(
    match: ResourceMatch,
    catalog: CheckedCatalog,
): Boolean = catalog.fits(configuration, match, owner = null) == Fit.YES

private fun occurrenceKey(value: LinkOccurrence): String =
    "${value.id.endpoint.value}:${value.source.value}:${ValuePath.serializer.toJsonCode(
        value.id.location.path,
    )}:${value.target.resource.value}"

/** The fit problems of these judgements, each once, in the order a projection of their links lists them. */
fun Collection<LinkJudgement>.fitInOrder(): List<ValueProblem> =
    filter { it.fit != null }.sortedByKeyOnce { occurrenceKey(it.occurrence) }.mapNotNull { it.fit }.distinct()

/** The problems of these judgements' broken links, each once, in the order a projection of their links lists them. */
fun Collection<LinkJudgement>.problemsInOrder(): List<ValueProblem> =
    filter { it.problem != null }.sortedByKeyOnce { occurrenceKey(it.occurrence) }.mapNotNull { it.problem }.distinct()

/** Sorts by [key] built once per element; the keys serialize paths, which costs too much to repeat on every comparison. */
fun <T> Iterable<T>.sortedByKeyOnce(key: (T) -> String): List<T> = map { key(it) to it }.sortedBy { it.first }.map { it.second }

fun projectionKey(value: LinkProjection): String =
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
            inlet = target.inlet,
        )
    } else {
        LinkProjection(
            contract = contract.id,
            first = target.resource,
            second = source,
            firstLocation = opposite?.id?.location?.path,
            secondLocation = id.location.path,
            inlet = target.inlet,
        )
    }

/** The endpoint of this relation an occurrence at [slot] holds, and the one it points at. */
private fun RelationContract.ends(slot: EndpointSlot): Pair<EndpointDefinition, EndpointDefinition> =
    if (slot == EndpointSlot.FIRST) first to second else second to first
