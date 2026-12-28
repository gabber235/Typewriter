package com.typewritermc.engine.views

import com.typewritermc.events.Event
import com.typewritermc.events.ExposedPick
import com.typewritermc.events.Origin
import com.typewritermc.events.SharedEvent
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

/**
 * [protagonist] selected the authored [resource] in the game, such as a camera point they look at. A panel pane that follows
 * the player opens it. The tool that lets players select raises it from a source, because only what a source raises is
 * observed by other engines, with that player as its origin. A pick nobody caused opens nothing.
 */
@TypewriterType(id = "5e8c1b7d3a9f4260b7d4e19c6f20a3c8")
data class ResourcePicked(
    val protagonist: Protagonist,
    val resource: ResourceId,
) : Event

/** Lets the panel engine hear what a player selects on their server. */
class SharesResourcePicks : SharedEvent<ResourcePicked> {
    override val event = ResourcePicked::class
}

/** Lets every member of the organization follow what a player selects, once that player shares it with them. */
class ResourcePicks : ExposedPick<ResourcePicked> {
    override val event = ResourcePicked::class

    override suspend fun permits(viewer: Origin): Boolean = viewer.principal.kind == PrincipalId.USER
}
