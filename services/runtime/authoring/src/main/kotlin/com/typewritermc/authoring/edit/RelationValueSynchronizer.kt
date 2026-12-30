package com.typewritermc.authoring.edit

import com.typewritermc.authoring.authoredTypeAt
import com.typewritermc.authoring.chosenUse
import com.typewritermc.authoring.id
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.record
import com.typewritermc.authoring.typedAt
import com.typewritermc.services.libs.utils.sha256Hex
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.endpoint
import com.typewritermc.types.items
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import skirout.editor.v1.authoring.ConnectIntent
import skirout.editor.v1.authoring.CounterpartChoice
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Keeps relation values canonical while intents replay: connecting, disconnecting or rewriting a link also writes
 * or clears its inverse occurrence, and deleting a resource clears the counterparts that reference it.
 */
class RelationValueSynchronizer(
    private val catalog: CheckedCatalog,
    private val contracts: List<RelationContract>,
) {
    fun connect(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        intent: EditIntent.ConnectRelationWrapper,
        seed: ItemSeed,
        problems: MutableList<ValueProblem>,
    ) {
        val source = intent.value.source
        if (source.source != source.id.location.resource) {
            problems += ValueProblem(location = source.id.location, code = "source_location_resource_mismatch")
            return
        }
        val contract = contracts.singleOrNull { it.first.id == source.id.endpoint || it.second.id == source.id.endpoint }
        if (contract == null) {
            problems += ValueProblem(location = source.id.location, code = "unknown_endpoint")
            return
        }
        val oppositeEndpoint = if (contract.first.id == source.id.endpoint) contract.second.id else contract.first.id
        val counterpartLocation =
            when (val counterpart = intent.value.counterpart) {
                null -> {
                    val targetRecord = resources[intent.value.target]
                    val binding =
                        targetRecord?.let {
                            ResourceValueMapper.counterpartBinding(
                                oppositeEndpoint,
                                intent.value.target,
                                it,
                                catalog,
                            )
                        } ?: CounterpartBinding.Missing
                    when (binding) {
                        is CounterpartBinding.Scalar -> {
                            val target = LinkTarget(resource = source.source, opposite = source.id.location.path, inlet = null)
                            clearPreviousOpposite(
                                resources,
                                LinkOccurrence(
                                    id = LinkOccurrenceId(endpoint = oppositeEndpoint, location = binding.location),
                                    source = intent.value.target,
                                    target = target,
                                ),
                                target,
                                problems,
                            )
                            writeLink(resources, binding.location, oppositeEndpoint, target, problems)
                            binding.location
                        }

                        is CounterpartBinding.Collection -> {
                            appendDirectLink(
                                resources,
                                binding.location,
                                oppositeEndpoint,
                                LinkTarget(resource = source.source, opposite = source.id.location.path, inlet = null),
                                seed,
                                problems,
                            )
                        }

                        CounterpartBinding.ExplicitChoice -> {
                            problems += ValueProblem(location = source.id.location, code = "counterpart_choice_required")
                            return
                        }

                        CounterpartBinding.Missing -> {
                            null
                        }
                    }
                }

                is CounterpartChoice.ExistingWrapper -> {
                    val existing = counterpart.value
                    val target = intent.value.target
                    if (existing.source != target || existing.id.location.resource != target) {
                        problems += ValueProblem(location = existing.id.location, code = "counterpart_resource_mismatch")
                        return
                    }
                    if (existing.id.endpoint != oppositeEndpoint) {
                        problems += ValueProblem(location = existing.id.location, code = "counterpart_endpoint_mismatch")
                        return
                    }
                    if (existing.id.location == source.id.location) {
                        problems += ValueProblem(location = existing.id.location, code = "self_link_requires_distinct_occurrences")
                        return
                    }
                    clearPreviousOpposite(
                        resources,
                        existing,
                        LinkTarget(resource = source.source, opposite = source.id.location.path, inlet = null),
                        problems,
                    )
                    if (problems.isNotEmpty()) return
                    writeLink(
                        resources,
                        existing.id.location,
                        existing.id.endpoint,
                        LinkTarget(resource = source.source, opposite = source.id.location.path, inlet = null),
                        problems,
                    )
                    existing.id.location
                }

                is CounterpartChoice.NewWrapper -> {
                    if (counterpart.value.containing.resource != intent.value.target) {
                        problems += ValueProblem(location = counterpart.value.containing, code = "counterpart_resource_mismatch")
                        return
                    }
                    val prepared =
                        (counterpart.value.prepared.content as? PreparedContent.RecordWrapper)?.record
                            ?: run {
                                problems += ValueProblem(location = counterpart.value.containing, code = "counterpart_requires_record")
                                return
                            }
                    if ((catalog.authoredTypeOf(prepared.configuration) as? Resolution.Ready)?.value is ResourceType.Partial) {
                        problems += ValueProblem(location = counterpart.value.containing, code = "counterpart_type_pending")
                        return
                    }
                    val actual = prepared.configuration.chosenUse
                    val materialized = DataValue.named(actual, DataValue.RecordWrapper(prepared.payload))
                    val targetRecord = resources[intent.value.target]
                    val embedded =
                        if (targetRecord?.declaresCollection(counterpart.value.containing, catalog) == true) {
                            val current = targetRecord.collectionValue(counterpart.value.containing, catalog, problems) ?: return
                            val item = seed.item(counterpart.value.containing)
                            insert(
                                resources,
                                EditIntent.createInsert(
                                    at = counterpart.value.containing,
                                    after = current.itemsOrNull()?.lastOrNull()?.id,
                                    item = ListItem(id = item, value = materialized),
                                ),
                                catalog,
                                problems,
                            )
                            counterpart.value.containing.item(item)
                        } else {
                            update(resources, counterpart.value.containing, materialized, problems)
                            counterpart.value.containing
                        }
                    if (problems.isNotEmpty()) return
                    val resolvedTargetRecord = resources[intent.value.target] ?: return
                    val locations =
                        ResourceValueMapper
                            .declaredLocations(
                                oppositeEndpoint,
                                intent.value.target,
                                resolvedTargetRecord,
                                catalog,
                            ).filter { it.path.startsWith(embedded.path) }
                    if (locations.size != 1) {
                        problems += ValueProblem(location = counterpart.value.containing, code = "new_counterpart_location_ambiguous")
                        return
                    }
                    val location = locations.single()
                    writeLink(
                        resources,
                        location,
                        oppositeEndpoint,
                        LinkTarget(resource = source.source, opposite = source.id.location.path, inlet = null),
                        problems,
                    )
                    location
                }

                else -> {
                    unknownVariant(counterpart)
                }
            }
        if (problems.isNotEmpty()) return
        val sourceTarget = LinkTarget(resource = intent.value.target, opposite = counterpartLocation?.path, inlet = intent.value.inlet)
        clearPreviousOpposite(resources, source, sourceTarget, problems)
        if (problems.isNotEmpty()) return
        writeLink(
            resources,
            source.id.location,
            source.id.endpoint,
            sourceTarget,
            problems,
        )
    }

    fun synchronizeValueMutation(
        before: List<LinkOccurrence>,
        resources: MutableMap<ResourceId, AuthoringRecord>,
        at: ValueLocation,
        seed: ItemSeed,
        problems: MutableList<ValueProblem>,
    ) {
        if (problems.isNotEmpty()) return
        val intended = resourceLinks(resources, at).associateBy(LinkOccurrence::id)
        val previous = before.associateBy(LinkOccurrence::id)
        previous.values.filter { intended[it.id] != it }.forEach { occurrence ->
            clearOppositeIfPresent(resources, occurrence, problems)
        }
        if (problems.isNotEmpty()) return
        intended.values.filter { previous[it.id] != it }.forEachIndexed { offset, occurrence ->
            val contract = contracts.singleOrNull { it.first.id == occurrence.id.endpoint || it.second.id == occurrence.id.endpoint }
            if (contract == null) {
                problems += ValueProblem(location = occurrence.id.location, code = "unknown_endpoint")
                return@forEachIndexed
            }
            val oppositeEndpoint = if (contract.first.id == occurrence.id.endpoint) contract.second.id else contract.first.id
            val counterpart =
                occurrence.target.opposite?.let { path ->
                    val location = ValueLocation(resource = occurrence.target.resource, path = path)
                    CounterpartChoice.ExistingWrapper(
                        LinkOccurrence(
                            id = LinkOccurrenceId(endpoint = oppositeEndpoint, location = location),
                            source = occurrence.target.resource,
                            target = LinkTarget(resource = occurrence.source, opposite = occurrence.id.location.path, inlet = null),
                        ),
                    )
                }
            connect(
                resources,
                EditIntent.ConnectRelationWrapper(
                    ConnectIntent(
                        source = occurrence,
                        target = occurrence.target.resource,
                        counterpart = counterpart,
                        inlet = occurrence.target.inlet,
                    ),
                ),
                seed.offset(offset),
                problems,
            )
        }
    }

    private fun clearOppositeIfPresent(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        occurrence: LinkOccurrence,
        problems: MutableList<ValueProblem>,
    ) {
        val opposite = occurrence.target.opposite ?: return
        val location = ValueLocation(resource = occurrence.target.resource, path = opposite)
        val current = resourceLinks(resources, location).singleOrNull { it.id.location == location } ?: return
        if (current.target.resource == occurrence.source && current.target.opposite == occurrence.id.location.path) {
            clearLocation(resources, location, problems)
        }
    }

    private fun clearPreviousOpposite(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        proposed: LinkOccurrence,
        target: LinkTarget,
        problems: MutableList<ValueProblem>,
    ) {
        val current = resourceLinks(resources, proposed.id.location).singleOrNull { it.id == proposed.id } ?: return
        if (current.target == target) return
        val opposite = current.target.opposite ?: return
        val location = ValueLocation(resource = current.target.resource, path = opposite)
        val other =
            resourceLinks(resources, location).singleOrNull {
                it.id.location == location && it.target.resource == current.source
            }
        if (other != null) clearLocation(resources, location, problems)
    }

    private fun writeLink(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        location: ValueLocation,
        endpoint: EndpointId,
        target: LinkTarget,
        problems: MutableList<ValueProblem>,
    ) {
        val record = resources[location.resource]
        if (record == null) {
            problems += ValueProblem(location = location, code = "resource_missing")
            return
        }
        val current = record.valueAt(location.path)
        if (current == null) {
            val item = location.path.segments.lastOrNull() as? PathSegment.ItemWrapper
            val collection = location.copy(path = ValuePath(segments = location.path.segments.dropLast(1)))
            val binding =
                ResourceValueMapper.counterpartBinding(
                    endpoint,
                    location.resource,
                    record,
                    catalog,
                )
            if (item != null && binding is CounterpartBinding.Collection && binding.location == collection) {
                val named = record.authoredTypeAt(location.resource, location.path, catalog).namedType()
                val values = record.collectionValue(collection, catalog, problems)?.itemsOrNull()
                if (named == null) {
                    problems += unnamedLinkProblems(location, record)
                    return
                }
                if (values == null) return
                insert(
                    resources,
                    EditIntent.createInsert(
                        at = collection,
                        after = values.lastOrNull()?.id,
                        item =
                            ListItem(
                                id = item.id,
                                value = DataValue.named(named, DataValue.createLink(endpoint = endpoint, target = target)),
                            ),
                    ),
                    catalog,
                    problems,
                )
                return
            }
        }
        val named = current?.namedType() ?: record.authoredTypeAt(location.resource, location.path, catalog).namedType()
        if (named == null) {
            problems += unnamedLinkProblems(location, record)
            return
        }
        update(resources, location, DataValue.named(named, DataValue.createLink(endpoint = endpoint, target = target)), problems)
    }

    /**
     * Why a link at [location] of [record] has no named type: the problems of the record's own type when that does not
     * resolve, such as an argument its creator may not choose, otherwise expected_named_link for the position itself.
     */
    private fun unnamedLinkProblems(
        location: ValueLocation,
        record: AuthoringRecord,
    ): List<ValueProblem> {
        val own = (catalog.typeOf(location.resource, record.configuration) as? Resolution.Invalid)?.diagnostics.orEmpty()
        return own
            .map { ValueProblem(location = ValueLocation.of(location.resource), code = it.code) }
            .ifEmpty { listOf(ValueProblem(location = location, code = "expected_named_link")) }
    }

    private fun appendDirectLink(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        collection: ValueLocation,
        endpoint: EndpointId,
        target: LinkTarget,
        seed: ItemSeed,
        problems: MutableList<ValueProblem>,
    ): ValueLocation? {
        val record = resources[collection.resource]
        if (record == null) {
            problems += ValueProblem(location = collection, code = "expected_collection")
            return null
        }
        val current = record.collectionValue(collection, catalog, problems) ?: return null
        val items = current.itemsOrNull() ?: return null
        val item = seed.item(collection)
        val location = collection.item(item)
        val named = record.authoredTypeAt(location.resource, location.path, catalog).namedType()
        if (named == null) {
            problems += unnamedLinkProblems(location, record)
            return null
        }
        insert(
            resources,
            EditIntent.createInsert(
                at = collection,
                after = items.lastOrNull()?.id,
                item = ListItem(id = item, value = DataValue.named(named, DataValue.createLink(endpoint = endpoint, target = target))),
            ),
            catalog,
            problems,
        )
        return location.takeIf { problems.isEmpty() }
    }

    fun disconnect(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        occurrence: LinkOccurrenceId,
        problems: MutableList<ValueProblem>,
    ) {
        val current = resourceLinks(resources, occurrence.location).singleOrNull { it.id == occurrence }
        if (current == null) {
            problems += ValueProblem(location = occurrence.location, code = "link_occurrence_missing")
            return
        }
        clearLocation(resources, occurrence.location, problems)
        current.target.opposite?.let { opposite ->
            val other = ValueLocation(resource = current.target.resource, path = opposite)
            val oppositeValue = resources[other.resource]?.valueAt(other.path)
            val oppositeLink = (oppositeValue as? DataValue.NamedWrapper)?.payload as? DataValue.LinkWrapper
            if (oppositeLink != null && oppositeLink.value.target.resource == current.source) {
                clearLocation(resources, other, problems)
            }
        }
    }

    /** Clears the link that the surviving end of [projection] holds to the [deleted] resource. */
    fun clearCounterpart(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        deleted: ResourceId,
        projection: LinkProjection,
        problems: MutableList<ValueProblem>,
    ) {
        survivingLinks(resources, deleted, projection).forEach { clearLocation(resources, it, problems) }
    }

    /**
     * Removes the innermost collection item around the link that the surviving end of [projection] holds to the [deleted]
     * resource. The other links in that item end at both sides. A link outside any item is cleared.
     */
    fun removeCounterpartItem(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        deleted: ResourceId,
        projection: LinkProjection,
        problems: MutableList<ValueProblem>,
    ) {
        survivingLinks(resources, deleted, projection).forEach { link ->
            val segments = link.path.segments
            val depth = segments.indexOfLast { it is PathSegment.ItemWrapper } + 1
            val removed = if (depth == 0) link else link.copy(path = ValuePath(segments = segments.take(depth)))
            val before = resourceLinks(resources, removed)
            clearLocation(resources, removed, problems)
            before.forEach { clearOppositeIfPresent(resources, it, problems) }
        }
    }

    /**
     * Where the end of [projection] that is not [deleted] holds the link. Nowhere once [removeCounterpartItem] took the
     * item around it away for another link of the same delete.
     */
    private fun survivingLinks(
        resources: Map<ResourceId, AuthoringRecord>,
        deleted: ResourceId,
        projection: LinkProjection,
    ): List<ValueLocation> =
        listOf(projection.first to projection.firstLocation, projection.second to projection.secondLocation)
            .mapNotNull { (resource, path) -> path?.takeIf { resource != deleted }?.let { ValueLocation.of(resource, it) } }
            .filter { resources[it.resource]?.valueAt(it.path) != null }

    private fun clearLocation(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        location: ValueLocation,
        problems: MutableList<ValueProblem>,
    ) {
        val last = location.path.segments.lastOrNull()
        if (last is PathSegment.ItemWrapper) {
            val parent = location.copy(path = ValuePath(segments = location.path.segments.dropLast(1)))
            remove(resources, EditIntent.createRemove(at = parent, item = last.id), catalog, problems)
            return
        }
        val position = resources[location.resource]?.typedAt(location.resource, location.path, catalog)
        val nullable = position?.declared is TypeUse.NullableWrapper
        update(resources, location, if (nullable) DataValue.NULL else DataValue.UNFILLED, problems)
    }
}

/**
 * Seeds the ids of the relation items one intent creates: the edit's [batch] identity and the intent's [ordinal] in
 * it, so replaying the same edit creates the same items.
 */
data class ItemSeed(
    val batch: String,
    val ordinal: Int,
) {
    /** The seed of the intent [by] places after this one. */
    fun offset(by: Int): ItemSeed = copy(ordinal = ordinal + by)

    /** The id of the item this seed creates in [containing]. */
    fun item(containing: ValueLocation): ItemId {
        val content = "$batch:$ordinal:${containing.resource.value}:${ValuePath.serializer.toJsonCode(containing.path)}"
        return ItemId(value = "relation:${content.sha256Hex()}")
    }
}

private fun ValuePath.startsWith(prefix: ValuePath): Boolean =
    segments.size >= prefix.segments.size && segments.take(prefix.segments.size) == prefix.segments
