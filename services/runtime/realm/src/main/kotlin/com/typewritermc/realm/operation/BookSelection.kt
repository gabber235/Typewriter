package com.typewritermc.realm.operation

import com.typewritermc.authoring.authoredTypeAt
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.of
import com.typewritermc.authoring.text
import com.typewritermc.checking.InputIdentity
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.formula.ContentReferences
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.ConnectablePageDefinition
import com.typewritermc.library.FillableDefinition
import com.typewritermc.library.ImporterDefinition
import com.typewritermc.library.PagePoints
import com.typewritermc.library.PointDefinition
import com.typewritermc.library.ShareableDefinition
import com.typewritermc.library.isImportRule
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.authoring.filledListOf
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.field
import com.typewritermc.types.function
import com.typewritermc.types.items
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.ownsResources
import com.typewritermc.types.payload
import com.typewritermc.types.setValue
import com.typewritermc.types.with
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** Links out of a selection to one [target], from fields of one [type]. In the book they lead to an [outlet] instead. */
internal data class Leaving(
    val key: String,
    val target: ResourceId,
    val type: TypeUse,
    /** The field that holds the first of [links], and which item of it that is when it holds several. */
    val field: ValuePath,
    val item: ItemId?,
    val links: List<LinkOccurrence>,
    val outlet: ResourceId,
)

/**
 * What moves out of the book [from] when [selected] becomes a book of its own, and what goes over the edge of that. A value
 * that nothing but the selection reads goes along, since every use would else share it.
 */
internal class BookSelection(
    private val relations: RelationReads,
    val from: ResourceId,
    selected: List<ResourceId>,
) {
    private val catalog get() = relations.catalog
    private val inside = linkedSetOf<ResourceId>()

    /** Everything that moves and stands on a page. */
    val entries: List<ResourceId> = selected + valuesAlong(selected)

    private val links =
        relations.links.values.filterNot { link ->
            val relation = relations.contract(link.id.endpoint)
            // The overrides of an entry are part of it, and go where it goes.
            relation.ownsResources || relation.isImportRule || relation.id == ManagedConfigurationTargets.id
        }
    private val incoming = links.filter { it.target.resource in inside && it.source !in inside }.inOrder()
    private val outgoing = links.filter { it.source in inside && it.target.resource !in inside }.inOrder()

    /** Every name in a formula outside that means something that moves. */
    val named: List<LinkOccurrence> = incoming.filter { it.isName && it.target.resource.isShareable }

    /** Everything that something outside reads or links to by itself. */
    val shown: List<ResourceId> = incoming.map { it.target.resource }.filter { it.isShareable }.distinct()

    /** The links from outside to each entry that moves, which go through an inlet from now on. */
    val entered: Map<ResourceId, List<LinkOccurrence>> =
        incoming.filter { !it.isName && relations.connectablePageOf(it.target.resource) != null }.groupBy { it.target.resource }

    val leaving: List<Leaving> =
        outgoing
            .mapNotNull {
                it.leaving()
            }.groupBy { it.key }
            .values
            .map { same -> same.first().copy(links = same.flatMap { it.links }) }

    /**
     * The values that each use fills in with its own. One that reads something else that moves cannot be, since a use stands
     * outside, and neither can one that is worked out from what it is given.
     */
    val filled: List<ResourceId> =
        entries.filter { entry ->
            val type =
                relations
                    .recordOf(entry)
                    .configuration.arguments
                    .singleOrNull()
                    ?.type
            relations.isA(entry, FillableDefinition.id) && type != null && type.function == null &&
                links.none { it.source == entry && it.target.resource in inside }
        }

    /** Every other book that what moves still uses, with what it uses of it. */
    val imported: Map<ResourceId, List<ResourceId>> = importedByMoved()

    /** The books and configuration sets that use what moves. */
    val users: Set<ResourceId> = incoming.mapNotNullTo(linkedSetOf()) { relations.importerOf(it.source) }

    /** The entry that moves which [resource] is or belongs to. */
    fun entryWith(resource: ResourceId): ResourceId =
        generateSequence(resource) { relations.owners(it).singleOrNull() }.first { it in entries }

    private fun valuesAlong(selected: List<ResourceId>): List<ResourceId> {
        val along = mutableListOf<ResourceId>()
        selected.forEach(::take)
        while (true) {
            val next =
                relations.links.values
                    .filter { it.source in inside && it.target.resource !in inside && it.target.resource.isShareable }
                    .map { it.target.resource }
                    .distinct()
                    .filter(::isOnlyReadInside)
            if (next.isEmpty()) return along
            next.forEach(::take)
            along += next
        }
    }

    private fun take(root: ResourceId) {
        val pending = ArrayDeque(listOf(root))
        while (pending.isNotEmpty()) {
            val resource = pending.removeFirst()
            if (!inside.add(resource)) continue
            relations.reads.observeInput(InputIdentity.Value(ValueLocation.of(resource)))
            pending += relations.owned(resource)
        }
    }

    private fun isOnlyReadInside(value: ResourceId): Boolean =
        relations.bookOf(value) == from &&
            relations.links.values
                .filter { it.target.resource == value && !relations.contract(it.id.endpoint).ownsResources }
                .all { it.source in inside }

    private fun List<LinkOccurrence>.inOrder() = sortedWith(compareBy({ it.source.value }, { it.id.location.path.text }))

    private val LinkOccurrence.isName: Boolean get() = relations.contract(id.endpoint).id == ContentReferences.id

    private val ResourceId.isShareable: Boolean get() = relations.isA(this, ShareableDefinition.id)

    /** This link as one that leaves through an outlet, or null when its target stays shared, as a value or another book does. */
    private fun LinkOccurrence.leaving(): Leaving? {
        val to = target.resource
        if (isName || to.isShareable || relations.bookOf(to) != from || relations.connectablePageOf(to) == null) return null
        val record = relations.recordOf(source)
        val path = id.location.path.segments
        val around = record.valueAt(ValuePath(segments = path.dropLast(1)))
        val link = if (around != null && catalog.checked.filledListOf(around) != null) path.dropLast(1) else path
        val item = (link.lastOrNull() as? PathSegment.ItemWrapper)?.value?.id
        val field = ValuePath(segments = if (item == null) link else link.dropLast(1))
        val type = record.authoredTypeAt(source, field, catalog.checked) ?: return null
        val held = if (type is TypeUse.NullableWrapper) type.value.value else type
        return Leaving("${to.value}:$held", to, held, field, item, listOf(this), outlet = to)
    }

    private fun importedByMoved(): Map<ResourceId, List<ResourceId>> {
        val throughOutlets = leaving.flatMapTo(hashSetOf()) { out -> out.links.map { it.id } }
        val linked = outgoing.filter { it.id !in throughOutlets }.map { it.target.resource }
        val typed = inside.flatMap { resource -> relations.recordOf(resource).referencedDefinitions().mapNotNull { it.contentOwner() } }
        return (linked + typed)
            .filter { it !in inside }
            .distinct()
            .mapNotNull { used -> relations.bookOf(used)?.let { it to used } }
            .groupBy({ it.first }, { it.second })
    }
}

internal fun RelationReads.isA(
    resource: ResourceId,
    type: TypeDefinitionId,
): Boolean {
    val record = resources[resource] ?: return false
    observeForm(resource)
    return catalog.checked.isNominalSubtype(record.configuration.definition, type)
}

/** The book that [resource] is or belongs to, or null when it is in none. */
internal fun RelationReads.bookOf(resource: ResourceId): ResourceId? = importerOf(resource)?.takeIf { isA(it, BookDefinition.id) }

/** The book or configuration set that [resource] is or belongs to, or null for neither. */
internal fun RelationReads.importerOf(resource: ResourceId): ResourceId? =
    generateSequence(resource) { owners(it).singleOrNull() }.firstOrNull { isA(it, ImporterDefinition.id) }

/** The page that [resource] stands on, when things on it lead to and from each other. */
internal fun RelationReads.connectablePageOf(resource: ResourceId): ResourceId? {
    val page =
        if (isA(resource, PointDefinition.id)) {
            links.values
                .firstOrNull { it.source == resource && contract(it.id.endpoint).id == PagePoints.id }
                ?.target
                ?.resource
        } else {
            owners(resource).singleOrNull()
        }
    return page?.takeIf { isA(it, ConnectablePageDefinition.id) }
}

/** The name [resource] has, which is blank when nobody gave it one. */
internal fun RelationReads.nameOf(resource: ResourceId): String = textOf(resource, "name")

/** What a creator reads for [resource], also when it has no name. */
internal fun RelationReads.toldNameOf(resource: ResourceId): String = nameOf(resource).ifBlank { "without a name" }

internal fun RelationReads.titleOf(book: ResourceId): String = textOf(book, "title").ifBlank { "without a name" }

private fun RelationReads.textOf(
    resource: ResourceId,
    field: String,
): String = (recordOf(resource).fields.firstOrNull { it.name == field }?.value as? DataValue.StringValueWrapper)?.value.orEmpty()

/** The items of this list or set. */
internal fun DataValue.itemsInside(): List<ListItem> =
    when (this) {
        is DataValue.NamedWrapper -> payload.itemsInside()
        is DataValue.ListValueWrapper -> items
        is DataValue.SetValueWrapper -> items
        else -> emptyList()
    }

/** This list or set with [items] instead. */
internal fun DataValue.withItems(items: List<ListItem>): DataValue =
    when (this) {
        is DataValue.NamedWrapper -> DataValue.named(actualType, payload.withItems(items))
        is DataValue.ListValueWrapper -> DataValue.listValue(items)
        is DataValue.SetValueWrapper -> DataValue.setValue(items)
        else -> this
    }
