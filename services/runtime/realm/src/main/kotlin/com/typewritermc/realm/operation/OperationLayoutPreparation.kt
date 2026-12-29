@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.operation

import com.typewritermc.authoring.CarrierDefinition
import com.typewritermc.authoring.CheckedWriteResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphLayoutDefinition
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.PlacementAnchor
import com.typewritermc.authoring.name
import com.typewritermc.authoring.of
import com.typewritermc.authoring.typedAt
import com.typewritermc.operations.OperationPreparation
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.authoring.graphPlacementLocation
import com.typewritermc.realm.authoring.placementLocation
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.encodeGeneratedDefault
import com.typewritermc.types.ownsResources
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Lays out moved members when their destination is laid out as a graph, without inferring layout from presentation. */
internal class OperationLayoutPreparation(
    private val relations: RelationReads,
) {
    /**
     * Gives these members a graph placement around [anchor], or a collision free one without it, when [destination] is
     * a [GraphLayout].
     *
     * The members must already be owned by the destination. A member holding another placement kind, such as a
     * timeline entry placement, first receives a fresh graph placement when its placement field accepts one. Other
     * destinations, such as timeline pages, keep the members' placements untouched, and so do members whose type
     * publishes no placement field that can hold a graph placement.
     */
    context(operation: OperationPreparation)
    suspend fun List<ResourceId>.placeIn(
        destination: ResourceId,
        anchor: PlacementAnchor?,
    ) {
        if (isEmpty() || !destination.isA(GraphLayoutDefinition.id)) return
        val members = destination.ownedMembers(this)
        val moving = mapNotNull { id -> (id.graphPlacement() ?: id.freshGraphPlacement())?.let { id.at(it) } }
        val occupants = members.filterNot { it in this }.mapNotNull { id -> id.graphPlacement()?.let { id.at(it) } }
        val placed = with(relations.reads) { GraphGroupPlacement.place(moving, occupants, anchor) }
        placed.forEach { (draft, placement) ->
            draft.setX(placement.x)
            draft.setY(placement.y)
        }
    }

    private fun ResourceId.at(placement: ValueLocation) = LocatedGraphMember(placement, carries = isA(CarrierDefinition.id))

    private fun ResourceId.isA(type: TypeDefinitionId): Boolean {
        relations.observeForm(this)
        val record = requireNotNull(relations.resources[this]) { "Resource $value no longer exists." }
        return relations.catalog.checked.isNominalSubtype(record.configuration.definition, type)
    }

    /**
     * Resources this destination owns, through a recorded owned read, after checking every subject holds one exact
     * membership in it. The memberships are the ones this operation wrote, so the check reads its own writes.
     */
    private fun ResourceId.ownedMembers(subjects: List<ResourceId>): List<ResourceId> {
        val owningEndpoints =
            relations.catalog.relations
                .filter { it.ownsResources }
                .mapTo(hashSetOf()) { it.first.id }
        val memberships = relations.links.values.filter { it.source == this && it.id.endpoint in owningEndpoints }
        subjects.forEach { subject ->
            requireNotNull(memberships.singleOrNull { it.target.resource == subject }) {
                "Place resources in one exact destination ownership occurrence before preparing layout."
            }
        }
        return relations.owned(this)
    }

    /** Writes a default graph placement into this resource's placement field, when that field accepts one. */
    context(operation: OperationPreparation)
    private suspend fun ResourceId.freshGraphPlacement(): ValueLocation? {
        val catalog = relations.catalog
        val record = relations.resources[this] ?: return null
        relations.observeForm(this)
        val location = catalog.placementLocation(this, record) ?: return null
        // The authored value carries its actual placement kind, so the field's declared type decides.
        val declared = record.typedAt(this, location.path, catalog.checked)?.declared ?: return null
        if (!catalog.checked.isReadableAs(GraphPlacementDefinition.use.use, declared)) return null
        val checked = (catalog.checked.resolve(GraphPlacementDefinition.use.use) as Resolution.Ready).value
        val value = catalog.nativeBindings.bind(checked).encodeGeneratedDefault(GraphPlacement())
        val written = operation.checkedSet(location, value)
        check(written == CheckedWriteResult.Applied) { "The graph placement of $this was rejected: $written" }
        return location
    }

    /** Where this resource keeps its graph placement, which its type decides. */
    private fun ResourceId.graphPlacement(): ValueLocation? =
        relations.resources[this]?.let { record ->
            relations.observeForm(this)
            relations.catalog.graphPlacementLocation(this, record)
        }
}
