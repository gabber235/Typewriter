package com.typewritermc.realm.authoring

import com.typewritermc.formula.values.ResourceKey
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Every resource that owns [resource], whichever side holds each ownership link, in id order. More than one is a
 * structure finding; [OwnerOf] reads such a resource as having no owner.
 */
internal data class OwnersOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): List<ResourceId> =
        ownershipRelations
            .flatMap { linksAtEnd(resource, it.id, TraversalDirection.REVERSE) }
            .map { it.first }
            .distinct()
            .sortedBy { it.value }
}

/**
 * The resource that owns [resource], or null when it has none or more than one: a resource with two owners reads as
 * unowned everywhere, and its `multiple_immediate_owners` finding says why. An equal answer stops here, so an owner
 * gained or lost elsewhere in [OwnersOf] reruns no scope that already read null.
 */
internal data class OwnerOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<ResourceId?> {
    context(reads: RealmReads)
    override fun compute(): ResourceId? = reads.read(OwnersOf(resource)).singleOrNull()
}
