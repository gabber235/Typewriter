package com.typewritermc.realm.search

import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.types.requireValid
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.collection.ResourceLinkFilter
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The resources of [among], or of the whole view when it is null, that [filter] keeps, with the unsaved edits the view
 * holds. A filter that asks for more than one read may cost is refused before anything is read.
 */
internal fun AuthoringView.resourcesMatching(
    filter: ResourceFilter,
    among: Set<ResourceId>? = null,
): Set<ResourceId> {
    filter.requireBounded()
    val keeps = FilterConditions(this).of(filter)
    return resourcesAmong(among).filter { (id, record) -> keeps(id, record) }.keys
}

private typealias ResourceCondition = (ResourceId, AuthoringRecord) -> Boolean

/** Turns filters into conditions on one resource. Links, places and saved searches are followed once each. */
private class FilterConditions(
    private val view: AuthoringView,
) {
    private val saved = HashMap<ResourceId, ResourceCondition>()
    private val entered = HashSet<ResourceId>()

    fun of(filter: ResourceFilter): ResourceCondition =
        when (filter) {
            is ResourceFilter.TypeWrapper -> view.ofType(filter.value.requireValid())
            is ResourceFilter.WithinWrapper -> oneOf(view.ownershipClosure(setOf(filter.value.requireValid())))
            is ResourceFilter.LinksWrapper -> oneOf(view.linkedTo(filter.value))
            is ResourceFilter.AllWrapper -> all(filter.value.map(::of))
            is ResourceFilter.AnyWrapper -> any(filter.value.map(::of))
            is ResourceFilter.NotWrapper -> not(of(filter.value.filter))
            is ResourceFilter.SavedWrapper -> savedSearch(filter.value.requireValid())
            is ResourceFilter.Unknown -> throw IllegalArgumentException("The filter has a part of an unknown kind.")
        }

    private fun savedSearch(search: ResourceId): ResourceCondition {
        saved[search]?.let { return it }
        // It needs its own answer, which the check of its links reports.
        if (!entered.add(search)) return nothing
        val stored = view.savedSearch(search)
        val condition =
            when {
                stored == null || !stored.filter.isBounded() -> nothing
                stored.narrows == null -> of(stored.filter)
                else -> all(listOf(of(stored.filter), savedSearch(stored.narrows)))
            }
        entered.remove(search)
        saved[search] = condition
        return condition
    }

    private fun oneOf(resources: Set<ResourceId>): ResourceCondition = { id, _ -> id in resources }

    private fun all(parts: List<ResourceCondition>): ResourceCondition = { id, record -> parts.all { it(id, record) } }

    private fun any(parts: List<ResourceCondition>): ResourceCondition = { id, record -> parts.any { it(id, record) } }

    private fun not(part: ResourceCondition): ResourceCondition = { id, record -> !part(id, record) }

    private val nothing: ResourceCondition = { _, _ -> false }
}

/** Many resources share a configuration, so it is judged once. */
private fun AuthoringView.ofType(type: TypeDefinitionId): ResourceCondition {
    val judged = HashMap<TypeSelection, Boolean>()
    return { _, record ->
        judged.getOrPut(record.configuration) { catalog.checked.isNominalSubtype(record.configuration.definition, type) }
    }
}

private fun AuthoringView.linkedTo(link: ResourceLinkFilter): Set<ResourceId> {
    val target = link.target.requireValid()
    val ends = linkSteps(link.ends)
    val through = linkSteps(link.through)
    if (target !in resources) return emptySet()
    return steppedFrom(reachedFrom(setOf(target), through), ends)
}

/** The steps from a target to what links to it from any of [ends]. An end no relation of the catalog has leads nowhere. */
private fun AuthoringView.linkSteps(ends: List<EndpointId>): List<LinkStep> {
    val asked = ends.mapTo(hashSetOf()) { it.requireValid() }
    return catalog.relations.flatMap { relation ->
        buildList {
            if (relation.first.id in asked) add(LinkStep(relation.id, TraversalDirection.REVERSE))
            if (relation.second.id in asked) add(LinkStep(relation.id, TraversalDirection.FORWARD))
        }
    }
}

private fun ResourceFilter.isBounded(): Boolean = runCatching { requireBounded() }.isSuccess

private fun ResourceFilter.requireBounded() {
    var parts = 0

    fun count(added: Int) {
        parts += added
        require(parts <= MAX_FILTER_PARTS) { "A filter has at most $MAX_FILTER_PARTS parts." }
    }

    fun visit(
        filter: ResourceFilter,
        level: Int,
    ) {
        require(level <= MAX_FILTER_LEVELS) { "A filter has at most $MAX_FILTER_LEVELS levels." }
        count(1)
        when (filter) {
            is ResourceFilter.AllWrapper -> filter.value.forEach { visit(it, level + 1) }

            is ResourceFilter.AnyWrapper -> filter.value.forEach { visit(it, level + 1) }

            is ResourceFilter.NotWrapper -> visit(filter.value.filter, level + 1)

            is ResourceFilter.LinksWrapper -> count(filter.value.ends.size + filter.value.through.size)

            is ResourceFilter.TypeWrapper, is ResourceFilter.WithinWrapper, is ResourceFilter.SavedWrapper,
            is ResourceFilter.Unknown,
            -> Unit
        }
    }
    visit(this, level = 1)
}

private const val MAX_FILTER_LEVELS = 16
private const val MAX_FILTER_PARTS = 500
