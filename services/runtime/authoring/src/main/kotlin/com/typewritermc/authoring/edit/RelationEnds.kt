package com.typewritermc.authoring.edit

import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.catalog.EndpointDefinition
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ValueLocation

/** The target of a link that points back at this one. */
val LinkOccurrence.backTarget: LinkTarget get() = LinkTarget(resource = source, opposite = id.location.path, inlet = null)

/** The link at [location], on [endpoint], that points back at this one. */
fun LinkOccurrence.inverseAt(
    endpoint: EndpointId,
    location: ValueLocation,
): LinkOccurrence =
    LinkOccurrence(
        id = LinkOccurrenceId(endpoint = endpoint, location = location),
        source = location.resource,
        target = backTarget,
    )

/** The end of this contract across from [endpoint], which must be one of its two ends. */
fun RelationContract.oppositeOf(endpoint: EndpointId): EndpointDefinition = if (first.id == endpoint) second else first
