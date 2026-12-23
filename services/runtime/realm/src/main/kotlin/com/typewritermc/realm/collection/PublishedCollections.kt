package com.typewritermc.realm.collection

import com.typewritermc.authoring.Availability
import com.typewritermc.expression.descendants
import com.typewritermc.expression.operations.OperationProfile
import com.typewritermc.expression.operations.PortableOperationCatalog
import com.typewritermc.presentation.allNodes
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.types.requirePortable
import com.typewritermc.types.requireValid
import skirout.editor.v1.catalog.PresentationMaterial
import skirout.editor.v1.collection.CollectionFilter
import skirout.editor.v1.collection.CollectionFilterValue
import skirout.editor.v1.collection.ProjectedCollection
import skirout.editor.v1.collection.PublishedCollection
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.CollectionSearchProvider
import skirout.editor.v1.presentation.PresentationCollectionDefinition
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.kernel.v1.resource_id.ResourceId

/** A collection together with the presentation that publishes it. */
internal class Published(
    val material: PresentationMaterial,
    val definition: PresentationCollectionDefinition,
)

/** The collection the installed catalog publishes as [name]; two presentations can each publish one of the same source ID. */
internal fun AuthoringView.published(name: PublishedCollection): Published =
    catalog.presentationMaterials
        .filter { it.provider == name.provider && it.role == name.role && it.subject == name.subject }
        .firstNotNullOfOrNull { material ->
            material.dependencies.collections
                .find { it.sourceId == name.sourceId }
                ?.let { Published(material, it) }
        }
        ?: throw InvalidCollection("The presentation ${name.provider.name} publishes no collection ${name.sourceId} in that role.")

/**
 * Reads the rows of [source] a creator can choose and its filter keeps, unsaved edits included. Both decide before the
 * search, the count and the range, so no total counts a row that is not offered. [among] keeps the rows of those resources,
 * whatever key the collection gives them, where null keeps every row.
 */
internal fun AuthoringView.readProjectedCollection(
    source: ProjectedCollection,
    search: String,
    from: Int,
    limit: Int,
    among: Set<ResourceId>? = null,
): CollectionRange {
    val published = published(source.collection)
    val choosable = published.definition.selectability
    val filter = source.filter
    return readCollection(
        published.definition,
        CollectionView(
            among = among,
            where = if (filter == null) choosable else ExpressionNode.createAnd(left = choosable, right = published.checkedWhere(filter)),
            inputs = if (filter == null) emptyMap() else inputsOf(filter),
            search = search,
            from = from,
            limit = limit,
        ),
    )
}

/** The condition of [filter], which this presentation publishes for the collection and whose inputs the caller sent exactly. */
private fun Published.checkedWhere(filter: CollectionFilter): ExpressionNode {
    val where = filter.where
    if (material.searchesOf(definition.sourceId).none { it.where == where }) {
        throw InvalidCollection("The presentation ${material.provider.name} publishes no such filter for ${definition.sourceId}.")
    }
    val nodes = where.descendants().toList()
    nodes.filterIsInstance<ExpressionNode.CallWrapper>().map { it.value.operation }.forEach {
        if (PortableOperationCatalog.declaration(it)?.profile == OperationProfile.PANEL) {
            throw InvalidCollection("The filter of ${definition.sourceId} uses ${it.value}, which runs in the panel only.")
        }
    }
    val given = setOfNotNull(definition.rowBinding.id, definition.projection?.resourceBinding?.id)
    val read = nodes.filterIsInstance<ExpressionNode.InputWrapper>().mapTo(linkedSetOf()) { it.value.binding } - given
    val sent = filter.inputs.map { it.binding }
    if (sent.size != read.size || sent.toSet() != read) {
        throw InvalidCollection("The filter of ${definition.sourceId} reads ${read.names()}, but was sent ${sent.names()}.")
    }
    return where
}

private fun Collection<ExpressionBindingId>.names(): String = if (isEmpty()) "no inputs" else joinToString { it.value }

/** The value of each input of [filter]. A location is read once, from this view, and holds nothing when nothing is there. */
private fun AuthoringView.inputsOf(filter: CollectionFilter): Map<ExpressionBindingId, DataValue> {
    val reads = CapturedAuthoringReads(this)
    return filter.inputs.associate { input ->
        input.binding to
            when (val value = input.value) {
                is CollectionFilterValue.ValueWrapper -> {
                    value.value.requirePortable()
                }

                is CollectionFilterValue.LocationWrapper -> {
                    value.value.resource.requireValid()
                    value.value.path.requireValid()
                    when (val read = reads.authoredValue(value.value)) {
                        is Availability.Available -> read.value
                        is Availability.Unavailable -> DataValue.UNFILLED
                        is Availability.Failed -> throw InvalidCollection("The input ${input.binding.value}: ${read.diagnostic.message}")
                    }
                }

                is CollectionFilterValue.Unknown -> {
                    throw InvalidCollection("The input ${input.binding.value} has no known value.")
                }
            }
    }
}

/** Every search over the collection [sourceId] in the layout of this presentation. */
private fun PresentationMaterial.searchesOf(sourceId: String): List<CollectionSearchProvider> =
    layout
        .allNodes()
        .mapNotNull { (it.element as? PresentationElement.SearchInputWrapper)?.value?.provider }
        .flatMap { it.collectionSearches() }
        .filter { it.sourceId == sourceId }

private fun SearchProvider.collectionSearches(): List<CollectionSearchProvider> =
    when (this) {
        is SearchProvider.CollectionWrapper -> listOf(value)
        is SearchProvider.GateWrapper -> value.child.collectionSearches()
        is SearchProvider.DebounceWrapper -> value.child.collectionSearches()
        is SearchProvider.CacheWrapper -> value.child.collectionSearches()
        is SearchProvider.RankWrapper -> value.child.collectionSearches()
        is SearchProvider.LimitWrapper -> value.child.collectionSearches()
        is SearchProvider.DistinctWrapper -> value.child.collectionSearches()
        is SearchProvider.HistoryWrapper -> value.child.collectionSearches()
        is SearchProvider.SectionWrapper -> value.child.collectionSearches()
        is SearchProvider.MergeWrapper -> value.children.flatMap { it.collectionSearches() }
        else -> emptyList()
    }
