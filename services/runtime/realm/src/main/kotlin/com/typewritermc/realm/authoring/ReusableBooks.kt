package com.typewritermc.realm.authoring

import com.typewritermc.authoring.edit.LinkJudgement
import com.typewritermc.authoring.text
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.books.IsReused
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.library.BookFills
import com.typewritermc.library.BookPoints
import com.typewritermc.library.BookShows
import com.typewritermc.library.BookUses
import com.typewritermc.library.InletTargets
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.PagePoints
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Whether the book [book] runs only where another book uses it. */
context(reads: RealmReads)
internal fun isReused(book: ResourceId): Boolean = reads.read(IsReused(book))

/** Every book that has a use of the book [resource] in it, also through a book in between. */
internal data class BooksAround(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): Set<ResourceId> {
        val found = linkedSetOf<ResourceId>()
        val pending = ArrayDeque(listOf(resource))
        while (pending.isNotEmpty()) {
            sources(pending.removeFirst(), BookUses.id).mapNotNull { bookOf(it) }.forEach { if (found.add(it)) pending += it }
        }
        return found
    }
}

/** The kinds of page that the reusable book [resource] has an inlet or outlet on, so that a use of it can stand there. */
internal data class PageTypesToUseOn(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<skirout.editor.v1.type_catalog.TypeDefinitionId>> {
    context(reads: RealmReads)
    override fun compute(): Set<skirout.editor.v1.type_catalog.TypeDefinitionId> =
        targets(resource, BookPoints.id)
            .flatMap { targets(it, PagePoints.id) }
            .mapNotNullTo(linkedSetOf()) { tracked().configuredType(it) }
}

/**
 * Whether [used] is in a reusable book that does not show it to [user], who is outside of that book and links to it at
 * [endpoint]. The book itself is always there to be used, and a use of it can name its outlets, since what is connected
 * behind an outlet reads what that gives.
 */
context(reads: RealmReads)
internal fun isHiddenFrom(
    user: ResourceId,
    used: ResourceId,
    endpoint: EndpointId?,
): Boolean {
    val book = bookOf(used)?.takeIf { it != used && it != importerOf(user) } ?: return false
    if (!isReused(book) || used in targets(book, BookShows.id)) return false
    val names = relations.any { it.id == ContentReferences.id && it.first.id == endpoint }
    return !(names && tracked().configuredType(used) == OutletDefinition.id && book in targets(user, BookUses.id))
}

/** Relations of which both ends are in one book, since they say what that book is from the inside. */
private val WITHIN_BOOK: Set<RelationId> = setOf(BookFills.id, BookShows.id, InletTargets.id, PagePoints.id)

context(reads: RealmReads)
internal fun staysInBook(endpoint: EndpointId): Boolean =
    relations.find { it.first.id == endpoint || it.second.id == endpoint }?.id in WITHIN_BOOK

/** A link of a resource that goes through the border of a reusable book where it cannot. */
internal sealed interface BorderProblem {
    val at: ValueLocation

    /** The reusable book [book] does not show what this links to. */
    data class Hidden(
        val book: ResourceId,
        override val at: ValueLocation,
    ) : BorderProblem

    /** What this links to is in another book, and it can only be one of the same. */
    data class Outside(
        override val at: ValueLocation,
    ) : BorderProblem
}

/** Every such link that [resource] stores. Worked out where it is asked, as [unimportedUses] is. */
context(reads: RealmReads)
internal fun borderProblems(resource: ResourceId): List<BorderProblem> {
    if (importerOf(resource) == null) return emptyList()
    return reads
        .read(LinkJudgements.rows(listOf(resource)))
        .mapNotNull { (link, judged) -> borderProblem(judged, link.location) }
        .sortedBy { it.at.path.text }
}

context(reads: RealmReads)
private fun borderProblem(
    link: LinkJudgement,
    at: ValueLocation,
): BorderProblem? {
    val (source, target) = link.occurrence.source to link.occurrence.target.resource
    if (link.problem != null || source == target) return null
    val endpoint = link.occurrence.id.endpoint
    return when {
        staysInBook(endpoint) -> BorderProblem.Outside(at).takeUnless { bookOf(source) == bookOf(target) }
        linkUsesTarget(endpoint) && isHiddenFrom(source, target, endpoint) -> BorderProblem.Hidden(checkNotNull(bookOf(target)), at)
        else -> null
    }
}
