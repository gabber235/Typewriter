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
    val keeps = condition(filter)
    return resourcesAmong(among).filter { (id, record) -> keeps(id, record) }.keys
}

private typealias ResourceCondition = (ResourceId, AuthoringRecord) -> Boolean

/** [filter] as a condition on one resource. Links and ownership are followed once here, not for every resource. */
private fun AuthoringView.condition(filter: ResourceFilter): ResourceCondition =
    when (filter) {
        is ResourceFilter.TypeWrapper -> {
            ofType(filter.value.requireValid())
        }

        is ResourceFilter.WithinWrapper -> {
            val inside = ownershipClosure(setOf(filter.value.requireValid()))
            val keeps: ResourceCondition = { id, _ -> id in inside }
            keeps
        }

        is ResourceFilter.LinksWrapper -> {
            val linked = linkedTo(filter.value)
            val keeps: ResourceCondition = { id, _ -> id in linked }
            keeps
        }

        is ResourceFilter.AllWrapper -> {
            val parts = filter.value.map(::condition)
            val keeps: ResourceCondition = { id, record -> parts.all { it(id, record) } }
            keeps
        }

        is ResourceFilter.AnyWrapper -> {
            val parts = filter.value.map(::condition)
            val keeps: ResourceCondition = { id, record -> parts.any { it(id, record) } }
            keeps
        }

        is ResourceFilter.NotWrapper -> {
            val part = condition(filter.value.filter)
            val keeps: ResourceCondition = { id, record -> !part(id, record) }
            keeps
        }

        is ResourceFilter.Unknown -> {
            throw IllegalArgumentException("The filter has a part of an unknown kind.")
        }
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
            is ResourceFilter.TypeWrapper, is ResourceFilter.WithinWrapper, is ResourceFilter.Unknown -> Unit
        }
    }
    visit(this, level = 1)
}

private const val MAX_FILTER_LEVELS = 16
private const val MAX_FILTER_PARTS = 500
