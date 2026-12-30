@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.authoring

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.orNull
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.library.BookExclusions
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookImportDefinition
import com.typewritermc.library.BookImports
import com.typewritermc.library.BookTags
import com.typewritermc.library.TagExclusions
import com.typewritermc.library.TagImports
import com.typewritermc.library.TagParents
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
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

/**
 * What [resource] calls the books it imports, each name with the books that go by it. A book goes by the short names its
 * lines give it, and by its title when a line gives none or when a tag alone brings it in. The [reusable] books are apart
 * from the others: the name of one means its uses, where that of another stands before what is in it.
 */
internal data class ImportedBookNames(
    override val resource: ResourceId,
    val reusable: Boolean = false,
) : ResourceKey(),
    RealmQuery<Map<String, Set<ResourceId>>> {
    context(reads: RealmReads)
    override fun compute(): Map<String, Set<ResourceId>> {
        val given = shortNames()
        val named = linkedMapOf<String, MutableSet<ResourceId>>()
        reads.read(ImportedBooks(resource)).filter { isReused(it) == reusable }.forEach { book ->
            given[book].orEmpty().ifEmpty { listOf("") }.forEach { short ->
                val name = short.ifBlank { titleOf(book) }
                if (name != null) named.getOrPut(name) { linkedSetOf() } += book
            }
        }
        return named
    }

    /** The short name of each line of the list by its book, blank where it gives none. Each line is read apart, so an unfinished one costs no other its name. */
    context(reads: RealmReads)
    private fun shortNames(): Map<ResourceId, List<String>> {
        val authored = tracked()
        val lines = ValueLocation.of(resource).field(IMPORTS).field(BOOKS)
        return authored
            .members(boundCollectionPath(lines))
            .mapNotNull { authored.read(boundPath<BookImport>(lines.item(it), BookImportDefinition.id.use())).orNull() }
            .groupBy({ it.book.target.toSkir() }, { it.shortName })
    }
}

/** The field every importer keeps its [com.typewritermc.library.Imports] in, and the lines for single books in it. */
private const val IMPORTS = "imports"
private const val BOOKS = "books"

/** Every book and configuration set that can use the content of the book [resource]: [ImportedBooks] the other way around. */
internal data class ImportersOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): Set<ResourceId> {
        val tags = reachedOver(targets(resource, BookTags.id), setOf(TagParents.id), TraversalDirection.FORWARD)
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
        reachedOver(setOf(resource), setOf(TagParents.id), TraversalDirection.REVERSE).flatMapTo(linkedSetOf()) { sources(it, BookTags.id) }
}

context(reads: RealmReads)
internal fun targets(
    of: ResourceId,
    relation: RelationId,
): Set<ResourceId> = linksAtEnd(of, relation, TraversalDirection.FORWARD).mapTo(linkedSetOf()) { it.second }

context(reads: RealmReads)
internal fun sources(
    of: ResourceId,
    relation: RelationId,
): Set<ResourceId> = linksAtEnd(of, relation, TraversalDirection.REVERSE).mapTo(linkedSetOf()) { it.first }
