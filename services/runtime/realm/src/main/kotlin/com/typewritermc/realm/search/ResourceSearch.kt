package com.typewritermc.realm.search

import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.SearchMatch
import com.typewritermc.realm.authoring.SearchQuery
import com.typewritermc.realm.authoring.SearchRank
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.realm.catalog.ownershipRelationIds
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId

/**
 * One search over every authored resource. An empty [query] finds all of them. [among] keeps exactly those resources and
 * nothing they own, where null keeps every resource and an empty set none. [from] and [limit] take a range of the ordered
 * matches.
 */
internal data class ResourceSearch(
    val query: String = "",
    val among: Set<ResourceId>? = null,
    val from: Int = 0,
    val limit: Int,
) {
    init {
        require(from >= 0) { "A search range cannot start before the first match." }
        require(limit > 0) { "A search range must ask for at least one match." }
    }
}

/** A found resource as the searched view holds it; [rank] is null when the search had no text to match. */
internal class ResourceHit(
    val resource: ResourceId,
    val record: AuthoringRecord,
    val rank: SearchRank?,
)

/** The matches of the asked range, and how many the search has in [total]. */
internal class ResourceSearchRange(
    val hits: List<ResourceHit>,
    val total: Int,
)

/**
 * Finds the resources of this view that [search] asks for, with the unsaved edits the view holds. The restriction runs
 * before any text is compared, and ranking over every match before the range is taken: the best match first, then by name,
 * then by resource ID. Without search text the resources follow their ID. The realm root is never found, since it is the
 * shell itself, while its sections stay searchable for navigation.
 *
 * Search a captured view, since the first search of a saved view prepares the text of every resource.
 */
internal fun AuthoringView.searchResources(search: ResourceSearch): ResourceSearchRange {
    val types = catalog.checked
    val root = catalog.realmRoot
    // Many resources share a configuration, so it is judged once.
    val isRoot = HashMap<TypeDefinitionId, Boolean>()
    return rankedResources(search.query, search.from, search.limit, search.among) { _, record ->
        val type = record.configuration.definition
        !isRoot.getOrPut(type) { type == root || types.isNominalSubtype(type, root) }
    }
}

/**
 * The resources of this view, or those of [among] it holds. Only the asked resources are looked up, so a read of a few does
 * not go over the rest.
 */
internal fun AuthoringView.resourcesAmong(among: Set<ResourceId>?): Map<ResourceId, AuthoringRecord> =
    if (among == null) resources else buildMap { among.forEach { id -> resources[id]?.let { put(id, it) } } }

/**
 * The resources of [among], or of the whole view when it is null, that [allowed] keeps and that match [query],
 * ranked before the range of [limit] from [from] is taken: the best match first, then by name, then by resource ID, or by
 * ID alone without a query.
 */
internal fun AuthoringView.rankedResources(
    query: String,
    from: Int,
    limit: Int,
    among: Set<ResourceId>? = null,
    allowed: (ResourceId, AuthoringRecord) -> Boolean = { _, _ -> true },
): ResourceSearchRange {
    require(from >= 0) { "A search range cannot start before the first match." }
    require(limit > 0) { "A search range must ask for at least one match." }
    val candidates = resourcesAmong(among).entries.filter { (id, record) -> allowed(id, record) }
    val words = SearchQuery.of(query)
    val found =
        if (words == null) {
            candidates.map { (id, record) -> Found(id, record, null) }
        } else {
            val texts = searchTexts
            candidates.mapNotNull { (id, record) -> words.match(texts.getValue(id))?.let { Found(id, record, it) } }
        }
    return ResourceSearchRange(
        hits =
            found
                .sortedWith(compareBy<Found, SearchMatch?>(nullsLast()) { it.match }.thenBy { it.resource.value })
                .drop(from)
                .take(limit)
                .map { ResourceHit(it.resource, it.record, it.match?.rank) },
        total = found.size,
    )
}

private class Found(
    val resource: ResourceId,
    val record: AuthoringRecord,
    val match: SearchMatch?,
)

/** [contexts] and every resource their judged ownership links reach, first end to second. */
internal fun AuthoringView.ownershipClosure(contexts: Set<ResourceId>): Set<ResourceId> =
    reachedFrom(contexts, catalog.ownershipRelationIds.map { LinkStep(it, TraversalDirection.FORWARD) })

/** Following the judged links of [relation] in [direction]. */
internal data class LinkStep(
    val relation: RelationId,
    val direction: TraversalDirection,
)

/** [start] and every resource that any number of [steps] reach from it, read node by node. */
internal fun AuthoringView.reachedFrom(
    start: Set<ResourceId>,
    steps: List<LinkStep>,
): Set<ResourceId> {
    val reached = start.toMutableSet()
    var pending = start
    while (pending.isNotEmpty()) {
        pending = steppedFrom(pending, steps).filterTo(linkedSetOf()) { reached.add(it) }
    }
    return reached
}

/** What one of [steps] reaches from any resource of [start]. */
internal fun AuthoringView.steppedFrom(
    start: Set<ResourceId>,
    steps: List<LinkStep>,
): Set<ResourceId> =
    read { reads ->
        start.flatMapTo(linkedSetOf()) { resource ->
            steps.flatMap { step ->
                with(reads) { linksAtEnd(resource, step.relation, step.direction) }
                    .map { if (step.direction == TraversalDirection.FORWARD) it.second else it.first }
            }
        }
    }
