package com.typewritermc.realm.operation

import com.typewritermc.authoring.Carrier
import com.typewritermc.authoring.CarrierDefinition
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDraftProjection
import com.typewritermc.authoring.orNull
import com.typewritermc.realm.authoring.RelationReads
import skirout.kernel.v1.resource_id.ResourceId

/**
 * These resources, then everything that lies on the ones among them that carry, however deep.
 *
 * A member lies on the smallest [Carrier] of its graph that its middle is over, and a carrier only on a larger one.
 */
internal fun RelationReads.withLoad(roots: List<ResourceId>): List<ResourceId> {
    val carrying = roots.filter(::carries)
    if (carrying.isEmpty()) return roots
    val load =
        carrying
            .mapNotNull { owners(it).singleOrNull() }
            .distinct()
            .flatMap { graph ->
                val members = owned(graph).mapNotNull { id -> placementOf(id)?.let { id to GraphMember(it, carries(id)) } }.toMap()
                val smallestFirst = members.filterValues { it.carries }.toList().sortedBy { (_, carrier) -> carrier.size }

                fun holderOf(id: ResourceId): ResourceId? {
                    val member = members.getValue(id)
                    return smallestFirst
                        .firstOrNull { (other, carrier) ->
                            other != id && (!member.carries || carrier.size > member.size) && carrier.holdsMiddleOf(member)
                        }?.first
                }
                members.keys.filter { id -> generateSequence(id, ::holderOf).any { it in carrying } }.sortedBy { it.value }
            }
    return (roots + load).distinct()
}

private fun RelationReads.carries(id: ResourceId): Boolean {
    observeForm(id)
    val record = resources[id] ?: return false
    return catalog.checked.isNominalSubtype(record.configuration.definition, CarrierDefinition.id)
}

/** Where [id] stands, or null when it stands on no graph or its placement cannot be read. */
private fun RelationReads.placementOf(id: ResourceId): GraphPlacement? {
    observeForm(id)
    val location = resources[id]?.let { catalog.graphPlacementLocation(id, it) } ?: return null
    return with(reads) {
        val draft = GraphPlacementDraftProjection.read(location).orNull() ?: return null
        GraphPlacement(
            x = draft.x.orNull() ?: return null,
            y = draft.y.orNull() ?: return null,
            width = draft.width.orNull() ?: return null,
            height = draft.height.orNull() ?: return null,
        )
    }
}

private val GraphMember.size: Long get() = placement.width.toLong() * placement.height

/** Whether the middle of [member] is over this, counted in halves so no middle is rounded. */
private fun GraphMember.holdsMiddleOf(member: GraphMember): Boolean {
    val middleX = 2L * member.placement.x + member.placement.width
    val middleY = 2L * member.placement.y + member.placement.height
    return middleX >= 2L * placement.x && middleX < 2L * (placement.x.toLong() + placement.width) &&
        middleY >= 2L * placement.y && middleY < 2L * (placement.y.toLong() + placement.height)
}
