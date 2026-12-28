package com.typewritermc.library

import com.typewritermc.authoring.CompilationUnit
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterRelationFamily
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.type_catalog.RelationFamilyId

/** What can use the content of books: only that of the books its [imports] bring in, and of itself when it is a book. */
@TypewriterRecordContract
interface Importer : CompilationUnit {
    val imports: Imports
}

/**
 * The books an [Importer] can use. A tag brings in every book that has it or a tag below it. An exclude always wins,
 * also over a book that [books] names. Imports do not pass on: what an imported book imports stays out.
 */
@TypewriterType(id = "f49648fedfcc4f689bb78a21b1de7776")
data class Imports(
    val books: List<BookImport> = emptyList(),
    val tags: Set<Ref<TagImports.Importer, Tag>> = emptySet(),
    val excludedBooks: Set<Ref<BookExclusions.Importer, Book>> = emptySet(),
    val excludedTags: Set<Ref<TagExclusions.Importer, Tag>> = emptySet(),
)

/** One imported book, and the [shortName] the importer calls it by. A blank one leaves the book its own title. */
@TypewriterType(id = "221ce3450d4e4b31bdfd7b1502c2922a")
data class BookImport(
    val book: Ref<BookImports.Importer, Book>,
    val shortName: String = "",
)

/**
 * The link says what its first endpoint may use, not that it uses it. So an engine that lacks the book at the other end
 * still runs the importer, and an author changes such links in the import list only, never by linking two resources.
 */
@TypewriterRelationFamily(IMPORT_RULE_RELATION_FAMILY_ID)
interface ImportRule

const val IMPORT_RULE_RELATION_FAMILY_ID = "library.imports"

/** Whether this relation is an [ImportRule]. */
val RelationContract.isImportRule: Boolean
    get() = RelationFamilyId(value = IMPORT_RULE_RELATION_FAMILY_ID) in families

@ReferenceContract("99d84461f35349109d7a070f94358097")
interface BookImportsContract : ImportRule {
    interface Importer : Many<com.typewritermc.library.Importer>

    /** An import says nothing without its book, so it goes with the book, short name included. */
    @DeletionPolicy(RelationDeletePolicy.REMOVE_ITEM)
    interface Book : Many<com.typewritermc.library.Book>
}

@ReferenceContract("8010a5ce30df40e3aab49759edd549ca")
interface TagImportsContract : ImportRule {
    interface Importer : Many<com.typewritermc.library.Importer>

    interface Tag : Many<com.typewritermc.library.Tag>
}

@ReferenceContract("d958c4612b4b4c58b423b20afda980d6")
interface BookExclusionsContract : ImportRule {
    interface Importer : Many<com.typewritermc.library.Importer>

    interface Book : Many<com.typewritermc.library.Book>
}

@ReferenceContract("533ee3d415b74eaa886bf6ac2a8dcd90")
interface TagExclusionsContract : ImportRule {
    interface Importer : Many<com.typewritermc.library.Importer>

    interface Tag : Many<com.typewritermc.library.Tag>
}
