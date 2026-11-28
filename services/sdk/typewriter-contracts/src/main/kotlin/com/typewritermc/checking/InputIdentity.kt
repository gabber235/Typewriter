package com.typewritermc.checking

import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.SelectionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

sealed interface InputIdentity {
    data class Value(
        val at: ValueLocation,
    ) : InputIdentity

    /** The whole record of [resource]: its existence, configuration, values and declarations. */
    data class Resource(
        val resource: ResourceId,
    ) : InputIdentity

    data class Existence(
        val resource: ResourceId,
    ) : InputIdentity

    data class Form(
        val at: ValueLocation,
    ) : InputIdentity

    data class Membership(
        val at: ValueLocation,
    ) : InputIdentity

    data class Order(
        val at: ValueLocation,
    ) : InputIdentity

    data class Selection(
        val query: SelectionId,
    ) : InputIdentity

    /**
     * The links of [relation], or of every relation when null, at [resource]: where it is the first end
     * ([TraversalDirection.FORWARD]), the second ([TraversalDirection.REVERSE]), or either.
     */
    data class Incoming(
        val resource: ResourceId,
        val relation: RelationId?,
        val direction: TraversalDirection = TraversalDirection.BOTH,
    ) : InputIdentity

    /** The types [resource] declares. */
    data class Types(
        val resource: ResourceId,
    ) : InputIdentity

    data class Catalog(
        val generation: CatalogGeneration,
    ) : InputIdentity
}
