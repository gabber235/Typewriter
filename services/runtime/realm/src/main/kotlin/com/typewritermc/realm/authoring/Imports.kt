package com.typewritermc.realm.authoring

import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.library.BookExclusions
import com.typewritermc.library.BookImports
import com.typewritermc.library.BookTags
import com.typewritermc.library.TagExclusions
import com.typewritermc.library.TagImports
import com.typewritermc.library.TagParents
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The other books whose content [resource], a book or a configuration set, can use: this is the one place that says so.
 * An exclude wins over every import, what an imported book imports stays out, and a book is never its own import.
 */
internal data class ImportedBooks(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): Set<ResourceId> = named(BookImports.id, TagImports.id) - named(BookExclusions.id, TagExclusions.id) - resource

    context(reads: RealmReads)
    private fun named(
        books: RelationId,
        tags: RelationId,
    ): Set<ResourceId> = targets(resource, books) + targets(resource, tags).flatMap { reads.read(TaggedBooks(it)) }
}

/** Every book and configuration set that can use the content of the book [resource]: [ImportedBooks] the other way around. */
internal data class ImportersOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): Set<ResourceId> {
        val tags = reaching(targets(resource, BookTags.id)) { targets(it, TagParents.id) }
        val naming = sources(resource, BookImports.id) + tags.flatMap { sources(it, TagImports.id) }
        return naming.filterTo(linkedSetOf()) { resource in reads.read(ImportedBooks(it)) }
    }
}

/** The books that have the tag [resource] or a tag below it. */
private data class TaggedBooks(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): Set<ResourceId> =
        reaching(setOf(resource)) { sources(it, TagParents.id) }.flatMapTo(linkedSetOf()) { sources(it, BookTags.id) }
}

/** [from] and all that [next] leads to, each once, so tags saved in a loop end too. */
private inline fun reaching(
    from: Set<ResourceId>,
    next: (ResourceId) -> Set<ResourceId>,
): Set<ResourceId> {
    val seen = from.toMutableSet()
    val pending = ArrayDeque(from)
    while (pending.isNotEmpty()) next(pending.removeFirst()).forEach { if (seen.add(it)) pending += it }
    return seen
}

context(reads: RealmReads)
private fun targets(
    of: ResourceId,
    relation: RelationId,
): Set<ResourceId> = linksAtEnd(of, relation, TraversalDirection.FORWARD).mapTo(linkedSetOf()) { it.second }

context(reads: RealmReads)
private fun sources(
    of: ResourceId,
    relation: RelationId,
): Set<ResourceId> = linksAtEnd(of, relation, TraversalDirection.REVERSE).mapTo(linkedSetOf()) { it.first }
