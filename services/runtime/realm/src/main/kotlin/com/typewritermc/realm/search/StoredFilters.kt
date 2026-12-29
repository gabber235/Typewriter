package com.typewritermc.realm.search

import com.typewritermc.authoring.field
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.searches.FilterAllDefinition
import com.typewritermc.searches.FilterAnyOfDefinition
import com.typewritermc.searches.FilterLinkedDefinition
import com.typewritermc.searches.FilterNotDefinition
import com.typewritermc.searches.FilterOfTypeDefinition
import com.typewritermc.searches.FilterSavedDefinition
import com.typewritermc.searches.FilterWithinDefinition
import com.typewritermc.searches.SavedSearchDefinition
import com.typewritermc.types.field
import com.typewritermc.types.items
import com.typewritermc.types.requireValid
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.collection.ResourceLinkFilter
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId

/** What the saved search [filter] keeps, inside of what [narrows] finds. */
internal data class StoredSearch(
    val filter: ResourceFilter,
    val narrows: ResourceId?,
)

/** The saved search [search] as this view holds it, or null when that is no saved search. */
internal fun AuthoringView.savedSearch(search: ResourceId): StoredSearch? {
    val record = resources[search] ?: return null
    if (!catalog.checked.isNominalSubtype(record.configuration.definition, SavedSearchDefinition.id)) return null
    return StoredSearch(storedFilter(record.field("filter")), record.field("narrows")?.linkedResource())
}

/** Whether this stored filter names a resource that is gone, so that a part of it matches nothing. */
internal fun DataValue?.namesGoneResource(): Boolean {
    var gone = false
    storedFilter(this) { gone = true }
    return gone
}

/**
 * A stored filter as one to read with. A part that is not filled in matches nothing, and [onGone] hears of each link
 * that lost its target.
 */
private fun storedFilter(
    stored: DataValue?,
    onGone: () -> Unit = {},
): ResourceFilter {
    val part = (stored as? DataValue.NamedWrapper)?.value ?: return NOTHING
    val fields = part.payload.unwrapNamed() as? DataValue.RecordWrapper ?: return NOTHING
    return StoredFilterFields(fields, onGone).filter(part.actualType.definition)
}

/** Reads the [fields] of one part of a stored filter. */
private class StoredFilterFields(
    private val fields: DataValue.RecordWrapper,
    private val onGone: () -> Unit,
) {
    fun filter(kind: TypeDefinitionId): ResourceFilter =
        when (kind) {
            FilterOfTypeDefinition.id -> ofType()
            FilterWithinDefinition.id -> linked("place", ResourceFilter::WithinWrapper)
            FilterLinkedDefinition.id -> linked("target", ::links)
            FilterSavedDefinition.id -> linked("search", ResourceFilter::SavedWrapper)
            FilterAllDefinition.id -> ResourceFilter.AllWrapper(parts())
            FilterAnyOfDefinition.id -> ResourceFilter.AnyWrapper(parts())
            FilterNotDefinition.id -> ResourceFilter.createNot(filter = storedFilter(fields.field("part"), onGone))
            else -> NOTHING
        }

    private fun ofType(): ResourceFilter =
        fields
            .field("type")
            ?.textOrNull()
            ?.let(::storedType)
            ?.let(ResourceFilter::TypeWrapper) ?: NOTHING

    private fun links(target: ResourceId): ResourceFilter =
        ResourceFilter.LinksWrapper(ResourceLinkFilter(ends = ends("ends"), target = target, through = ends("through")))

    private fun linked(
        name: String,
        filter: (ResourceId) -> ResourceFilter,
    ): ResourceFilter = fields.field(name)?.linkedResource()?.let(filter) ?: NOTHING.also { onGone() }

    private fun parts(): List<ResourceFilter> = fields.field("parts").itemValues().map { storedFilter(it, onGone) }

    private fun ends(name: String): List<EndpointId> =
        fields
            .field(name)
            .itemValues()
            .mapNotNull { it.textOrNull() }
            .map { EndpointId(value = it) }
}

/** The type a filter stores as [text], the `canonicalText` of its definition ID. */
private fun storedType(text: String): TypeDefinitionId? =
    runCatching { TypeDefinitionId.serializer.fromJsonCode(text).requireValid() }.getOrNull()

private fun DataValue.linkedResource(): ResourceId? = (unwrapNamed() as? DataValue.LinkWrapper)?.value?.target?.resource

private fun DataValue.textOrNull(): String? = (unwrapNamed() as? DataValue.StringValueWrapper)?.value

private fun DataValue?.itemValues(): List<DataValue> =
    (this?.unwrapNamed() as? DataValue.ListValueWrapper)?.items.orEmpty().map {
        it.value
    }

private val NOTHING = ResourceFilter.AnyWrapper(emptyList())
