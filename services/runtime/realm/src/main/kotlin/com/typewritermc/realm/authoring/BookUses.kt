package com.typewritermc.realm.authoring

import com.typewritermc.authoring.bind
import com.typewritermc.authoring.edit.LinkJudgement
import com.typewritermc.authoring.of
import com.typewritermc.authoring.orNull
import com.typewritermc.authoring.text
import com.typewritermc.configurations.ConfigurationDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookFields
import com.typewritermc.library.ImporterDefinition
import com.typewritermc.library.isImportRule
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.ownsResources
import com.typewritermc.types.toResourceId
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Something of [book] is used by what belongs to [importer], which does not import that book. */
internal data class MissingImport(
    val importer: ResourceId,
    val book: ResourceId,
)

/**
 * Whose list of imports counts for [resource]: the book or configuration set it is or belongs to, or null for neither. A
 * set that holds the overrides of one resource goes by the list of that resource, since it is part of it.
 *
 * The graph keeps an answer only for what owns something and for the importers themselves. Every other resource goes by
 * its owner, so a realm keeps no answer for each of its resources.
 */
context(reads: RealmReads)
internal fun importerOf(resource: ResourceId): ResourceId? {
    // [OwnersOf] is kept for every resource already, for its structure findings; [OwnerOf] would be one more.
    val answering = if (resource isA ImporterDefinition.id) resource else reads.read(OwnersOf(resource)).singleOrNull() ?: return null
    return reads.read(ImporterOf(answering))
}

/** What [importerOf] answers for everything the importer or owner [resource] owns itself. */
private data class ImporterOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<ResourceId?> {
    context(reads: RealmReads)
    override fun compute(): ResourceId? {
        val importer = (listOf(resource) + reads.read(OwnerChain(resource))).firstOrNull { it isA ImporterDefinition.id } ?: return null
        val overridden = targets(importer, ManagedConfigurationTargets.id).singleOrNull()?.takeUnless { it isA ConfigurationDefinition.id }
        return overridden?.let { importerOf(it) } ?: importer
    }
}

/** The book [resource] is or belongs to, or null when it is in none, so that using it needs no import. */
context(reads: RealmReads)
internal fun bookOf(resource: ResourceId): ResourceId? = importerOf(resource)?.takeIf { it isA BookDefinition.id }

context(reads: RealmReads)
private infix fun ResourceId.isA(type: TypeDefinitionId): Boolean {
    val authored = tracked()
    return authored.configuredType(this)?.let { authored.typeCatalog.isNominalSubtype(it, type) } == true
}

/** What [user] would have to import to use [used], or null when it can use it as things are. */
context(reads: RealmReads)
internal fun missingImport(
    user: ResourceId,
    used: ResourceId,
): MissingImport? {
    val importer = importerOf(user) ?: return null
    val book = bookOf(used) ?: return null
    return MissingImport(importer, book).takeUnless { importer == book || book in reads.read(ImportedBooks(importer)) }
}

/**
 * Whether a link at [endpoint] uses what it points at. The link of a book to its own pages and the lines of its imports
 * do not: the one says what the book is, the other what it may use.
 */
context(reads: RealmReads)
internal fun linkUsesTarget(endpoint: EndpointId): Boolean {
    val relation = relations.find { it.first.id == endpoint || it.second.id == endpoint } ?: return false
    return !relation.ownsResources && !relation.isImportRule
}

/**
 * What [link] would need imported, or null when it needs nothing. When both ends store the link, one of the two books
 * uses the other, so it is enough that one imports the other. A broken link has a finding of its own.
 */
context(reads: RealmReads)
private fun missingImport(link: LinkJudgement): MissingImport? {
    val (source, target) = link.occurrence.source to link.occurrence.target
    if (link.problem != null || source == target.resource || !linkUsesTarget(link.occurrence.id.endpoint)) return null
    val missing = missingImport(source, target.resource) ?: return null
    val importsBack = target.opposite != null && bookOf(missing.importer) in reads.read(ImportedBooks(missing.book))
    return missing.takeUnless { importsBack }
}

/** A use of something in a book that is not imported, [at] the link that makes it, or at the whole resource for a type. */
internal data class UnimportedUse(
    val missing: MissingImport,
    val at: ValueLocation,
)

/**
 * Everything [resource] uses of books it cannot use, through a link it holds or a type it names. Worked out where it is
 * asked, since a kept answer would cost memory for every resource of a realm.
 */
context(reads: RealmReads)
internal fun unimportedUses(resource: ResourceId): List<UnimportedUse> {
    // Nothing outside every book and configuration set has a list of imports to go by.
    if (importerOf(resource) == null) return emptyList()
    val linked =
        reads
            .read(LinkJudgements.rows(listOf(resource)))
            .mapNotNull { (link, judged) -> missingImport(judged)?.let { UnimportedUse(it, link.location) } }
    val named =
        tracked()
            .record(resource)
            ?.referencedDefinitions()
            .orEmpty()
            .mapNotNull { it.contentOwner() }
            .distinct()
            .mapNotNull { missingImport(resource, it) }
            .distinct()
            .map { UnimportedUse(it, ValueLocation.of(resource)) }
    return linked.sortedBy { it.at.path.text } + named
}

/** The resources of [among] that [user] can use as its imports are, and with [endpoint] through a link there. */
internal fun AuthoringView.usableBy(
    user: ResourceId,
    among: Set<ResourceId>,
    endpoint: EndpointId? = null,
): Set<ResourceId> =
    read { reads ->
        with(reads) {
            if (endpoint != null && staysInBook(endpoint)) return@with among.filterTo(linkedSetOf()) { bookOf(it) == bookOf(user) }
            if (endpoint != null && !linkUsesTarget(endpoint)) return@with among
            among.filterTo(linkedSetOf()) { missingImport(user, it) == null && !isHiddenFrom(user, it, endpoint) }
        }
    }

/** The title of [book], or null when it has none yet. */
context(reads: RealmReads)
internal fun titleOf(book: ResourceId): String? = tracked().read(BookFields.title.bind(book.toResourceId())).orNull()?.ifBlank { null }
