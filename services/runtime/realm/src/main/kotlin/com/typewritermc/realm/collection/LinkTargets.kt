package com.typewritermc.realm.collection

import com.typewritermc.authoring.edit.ResourceValueMapper
import com.typewritermc.authoring.edit.matches
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.usableBy
import com.typewritermc.realm.formula.concernsOverrides
import com.typewritermc.realm.formula.letsOverride
import com.typewritermc.realm.search.LinkStep
import com.typewritermc.realm.search.rankedResources
import com.typewritermc.realm.search.reachedFrom
import com.typewritermc.realm.search.resourcesAmong
import com.typewritermc.types.isAcyclic
import com.typewritermc.types.widest
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** The targets of the asked range, and how many there are in [total]. */
internal class LinkTargetRange(
    val targets: List<ResourceId>,
    val total: Int,
)

/**
 * Reads what the link [source] names can select in this view, unsaved edits included, or which of [among] it can select. A
 * target that is not legal is left out before the search, the count and the range, so a caller never pages past one and
 * never sees a total that counts it.
 */
internal fun AuthoringView.readLinkTargets(
    source: LinkTargetCollection,
    search: String,
    from: Int,
    limit: Int,
    among: Set<ResourceId>? = null,
): LinkTargetRange {
    val definition = source.collection?.let { published(it).definition }
    val legal = legalTargets(source.link, among)
    if (definition == null) {
        val found = rankedResources(search, from, limit, among = legal)
        return LinkTargetRange(found.hits.map { it.resource }, found.total)
    }
    val view = CollectionView(among = legal, where = definition.selectability, search = search, from = from, limit = limit)
    return readCollection(definition, view).let { range -> LinkTargetRange(range.rows.map { it.resource }, range.total) }
}

/**
 * The resources of [among], or of the whole view when it is null, that fit the slot at [link] and the other end of its
 * relation. Those a link to would close a cycle of an acyclic relation are left out: the ones that already lead to the
 * link's own resource, and that resource itself. So is what belongs to a book that is not imported there, and what an
 * override can not be linked to, as its findings would say.
 */
private fun AuthoringView.legalTargets(
    link: ValueLocation,
    among: Set<ResourceId>?,
): Set<ResourceId> {
    val types = catalog.checked
    val slot =
        resources[link.resource]?.let { ResourceValueMapper.linkSlot(link.resource, it, link.path, types) }
            ?: throw InvalidCollection("The resource ${link.resource.value} has no link at the asked place.")
    val relation =
        catalog.relations.find { it.first.id == slot.endpoint || it.second.id == slot.endpoint }
            ?: throw InvalidCollection("The link belongs to no relation of the catalog.")
    val linksOut = slot.endpoint == relation.first.id
    val otherEnd = (if (linksOut) relation.second else relation.first).resource.widest()
    val closing =
        if (relation.isAcyclic) {
            val towards = if (linksOut) TraversalDirection.REVERSE else TraversalDirection.FORWARD
            reachedFrom(setOf(link.resource), listOf(LinkStep(relation.id, towards)))
        } else {
            emptySet()
        }
    // Many resources share a configuration, so it is judged once.
    val accepted = HashMap<TypeSelection, Boolean>()
    val fitting =
        resourcesAmong(among)
            .filter { (id, record) ->
                id !in closing &&
                    accepted.getOrPut(record.configuration) { record.matches(slot.target, types) && record.matches(otherEnd, types) }
            }.keys
    return overridable(relation, usableBy(link.resource, fitting, slot.endpoint)) { other ->
        if (linksOut) link.resource to other else other to link.resource
    }
}

/** Those of [usable] that an override can be linked to through [relation], each at the [ends] a link to it would have. */
private fun AuthoringView.overridable(
    relation: RelationContract,
    usable: Set<ResourceId>,
    ends: (ResourceId) -> Pair<ResourceId, ResourceId>,
): Set<ResourceId> {
    if (!relation.concernsOverrides()) return usable
    return read { reads ->
        with(reads) {
            usable.filterTo(linkedSetOf()) { other ->
                val (first, second) = ends(other)
                relation.letsOverride(first, second)
            }
        }
    }
}
