package com.typewritermc.realm.collection

import com.typewritermc.authoring.edit.ResourceValueMapper
import com.typewritermc.authoring.edit.matches
import com.typewritermc.elements.ElementDefinition
import com.typewritermc.formula.books.LinkEnd
import com.typewritermc.formula.books.endOf
import com.typewritermc.formula.books.isA
import com.typewritermc.formula.books.linkIn
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.Point
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.bookOf
import com.typewritermc.realm.authoring.usableBy
import com.typewritermc.realm.formula.concernsOverrides
import com.typewritermc.realm.formula.letsOverride
import com.typewritermc.realm.search.LinkStep
import com.typewritermc.realm.search.rankedResources
import com.typewritermc.realm.search.reachedFrom
import com.typewritermc.realm.search.resourcesAmong
import com.typewritermc.types.definition
import com.typewritermc.types.isAcyclic
import com.typewritermc.types.widest
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** The targets of the asked range, and how many there are in [total]. */
internal class LinkTargetRange(
    val targets: List<ResourceId>,
    val total: Int,
)

/**
 * Reads what the link [source] names can select in this view, unsaved edits included, or which of [among] it can select. A
 * target that is not legal is left out before the search, the count and the range, so a caller never pages past one and
 * never sees a total that counts it.
 */
internal fun AuthoringView.readLinkTargets(
    source: LinkTargetCollection,
    search: String,
    from: Int,
    limit: Int,
    among: Set<ResourceId>? = null,
): LinkTargetRange {
    val definition = source.collection?.let { published(it).definition }
    val legal = legalTargets(source.link, among)
    if (definition == null) {
        val found = rankedResources(search, from, limit, among = legal)
        return LinkTargetRange(found.hits.map { it.resource }, found.total)
    }
    val view = CollectionView(among = legal, where = definition.selectability, search = search, from = from, limit = limit)
    return readCollection(definition, view).let { range -> LinkTargetRange(range.rows.map { it.resource }, range.total) }
}

/**
 * The resources of [among], or of the whole view when it is null, that fit the slot at [link] and the other end of its
 * relation. Those a link to would close a cycle of an acyclic relation are left out: the ones that already lead to the
 * link's own resource, and that resource itself. So is what belongs to a book that is not imported there, and what an
 * override can not be linked to, as its findings would say.
 *
 * A use of a book is there when one of its inlets leads to something that fits, and an outlet of the link's own book when
 * the link leads to entries, since what is behind it differs per use.
 */
private fun AuthoringView.legalTargets(
    link: ValueLocation,
    among: Set<ResourceId>?,
): Set<ResourceId> {
    val types = catalog.checked
    val slot =
        resources[link.resource]?.let { ResourceValueMapper.linkSlot(link.resource, it, link.path, types) }
            ?: throw InvalidCollection("The resource ${link.resource.value} has no link at the asked place.")
    val relation =
        catalog.relations.find { it.first.id == slot.endpoint || it.second.id == slot.endpoint }
            ?: throw InvalidCollection("The link belongs to no relation of the catalog.")
    val linksOut = slot.endpoint == relation.first.id
    val otherEnd = (if (linksOut) relation.second else relation.first).resource.widest()
    val closing =
        if (relation.isAcyclic) {
            val towards = if (linksOut) TraversalDirection.REVERSE else TraversalDirection.FORWARD
            reachedFrom(setOf(link.resource), listOf(LinkStep(relation.id, towards)))
        } else {
            emptySet()
        }
    val fitting = LinkFits(this, slot.target, otherEnd)
    val found = resourcesAmong(among).filter { (id, record) -> id !in closing && fitting.fits(id, record, link.resource) }
    return overridable(relation, usableBy(link.resource, found.keys, slot.endpoint)) { other ->
        if (linksOut) link.resource to other else other to link.resource
    }
}

/** Those of [usable] that an override can be linked to through [relation], each at the [ends] a link to it would have. */
private fun AuthoringView.overridable(
    relation: RelationContract,
    usable: Set<ResourceId>,
    ends: (ResourceId) -> Pair<ResourceId, ResourceId>,
): Set<ResourceId> {
    if (!relation.concernsOverrides()) return usable
    return read { reads ->
        with(reads) {
            usable.filterTo(linkedSetOf()) { other ->
                val (first, second) = ends(other)
                relation.letsOverride(first, second)
            }
        }
    }
}

/** Judges which resources of [view] a link can lead to that takes [slot] in its field and [otherEnd] in its relation. */
private class LinkFits(
    private val view: AuthoringView,
    private val slot: ResourceMatch,
    private val otherEnd: ResourceMatch,
) {
    private val types = view.catalog.checked

    private val leadsToEntries = otherEnd.definition?.let { types.isNominalSubtype(it, ElementDefinition.id) } == true

    // Many resources share a configuration, so it is judged once.
    private val accepted = HashMap<TypeSelection, Boolean>()

    private val inlets by lazy {
        view.resources.entries
            .filter { (_, record) -> record.configuration.definition == InletDefinition.id }
            .groupBy({ (_, inlet) -> inlet.linkIn(Point::book.name)?.resource }, { (id, _) -> id })
    }

    /** Whether [record], stored for [id], fits a link that [from] stores. */
    fun fits(
        id: ResourceId,
        record: AuthoringRecord,
        from: ResourceId,
    ): Boolean =
        when {
            fits(record) -> true
            !leadsToEntries -> false
            record.configuration.definition == OutletDefinition.id -> view.inOneBook(id, from)
            else -> record.isA(BookUseDefinition.id, types) && fitsThroughInlet(id, record)
        }

    private fun fits(record: AuthoringRecord): Boolean =
        accepted.getOrPut(record.configuration) { record.matches(slot, types) && record.matches(otherEnd, types) }

    private fun fitsThroughInlet(
        id: ResourceId,
        use: AuthoringRecord,
    ): Boolean =
        inlets[use.linkIn(BookUse::book.name)?.resource].orEmpty().any { inlet ->
            val end = types.endOf(LinkTarget(resource = id, opposite = null, inlet = inlet), view.resources::get)
            end is LinkEnd.At && fits(end.record)
        }
}

private fun AuthoringView.inOneBook(
    one: ResourceId,
    other: ResourceId,
): Boolean = read { reads -> with(reads) { bookOf(one) == bookOf(other) } }
