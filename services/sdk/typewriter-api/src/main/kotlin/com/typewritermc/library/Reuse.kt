package com.typewritermc.library

import com.typewritermc.authoring.DraftBinding
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Element
import com.typewritermc.elements.Entry
import com.typewritermc.formula.Parameter
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.TypewriterTypeImports
import com.typewritermc.types.use

/**
 * An entry whose value formulas read by its name, also those of other books when a [Reusable] book shows it to them.
 * Nothing else leads to it, so without a name it does nothing.
 */
interface Shareable : Entry

object ShareableRules : Authoring {
    val named = ShareableDefinition.rules { name { nonBlank() } }
}

/** An entry whose value each use of a [Reusable] book can fill in with one of its own. */
interface Fillable : Shareable

/** How often a book runs. */
@TypewriterType(id = "3f6d0a5b1c9e4d27a8b04e7c62d1f935")
sealed interface Reuse {
    /** The book itself runs, once, and shows everything it has to the books that import it. */
    @TypewriterDisplay(
        name = "Runs once",
        description = "This book runs on its own. Books that import it share the same entries.",
        icon = "mdi:play-circle-outline",
    )
    data object Once : Reuse
}

/**
 * The book never runs by itself, but once for each of its uses. A use gives what [filled] lists, and the books that import
 * this one see only what [shown] lists. Everything else is hidden from them, so it can be rebuilt without breaking a use.
 */
@TypewriterType(id = "a4c81e7f52b34690bd1f6e9073c5a8d2")
@TypewriterDisplay(
    name = "Reusable",
    description = "This book runs only when another book uses it. Each use gets its own copy.",
    icon = "mdi:book-sync-outline",
)
data class Reusable(
    val filled: List<FilledPerUse> = emptyList(),
    val shown: Set<Ref<BookShows.Book, Shareable>> = emptySet(),
    /**
     * The use that took the place of what this book was made from. What was saved until then says no use, so what says none
     * is of this one. It is no link, since the book does not need the one its use is in.
     */
    val first: ResourceId? = null,
) : Reuse

/** What this setting of a book says of its uses, or null when the book runs by itself. */
fun DraftBinding.reusable(): ReusableDraft? = if (actualType?.definition == ReusableDefinition.id) ReusableDraft(this) else null

/**
 * Each use fills in [entry]. With [required] it has to, and the value the book gives it is only an example to look at while
 * editing. Without it, that value counts for every use that fills in nothing.
 */
@TypewriterType(id = "58e2b7c0d94f4a16835d0f2ba7e6c149")
data class FilledPerUse(
    val entry: Ref<BookFills.Book, Fillable>,
    val required: Boolean = true,
)

/**
 * A page of entries that links lead to and from. Only there can the outside connect to a [Reusable] book, so only there can
 * one stand. On a page such as the static one, entries do nothing by themselves.
 */
@TypewriterRecordContract
interface ConnectablePage : Page

/**
 * Where the outside connects to a [Reusable] book, at [placement] on one [page] of it. It is no entry: it has no handler,
 * and a page type says itself which entries it holds. So the [book] owns it, and it goes when its page does.
 */
@TypewriterRecordContract
interface Point : Resource {
    val book: Ref<BookPoints.Point, Book>
    val page: Ref<PagePoints.Point, ConnectablePage>
    val placement: GraphPlacement
    val name: String
}

/**
 * A link into this inlet of a use is a link to what it [leadsTo] in the copy of that use: the same types fit, and it asks for
 * the same inputs. Links know an input by the id it had when they were made. [replaced] remembers every input that is
 * gone and which one now stands for it, since the links are in books that whoever changes this one may not be able to edit.
 */
@TypewriterType(id = "c7190b5e3da84f62914ce8d7f0a2b635")
@TypewriterDisplay(name = "Inlet", icon = "material-symbols:login", color = "#009688")
data class Inlet(
    override val book: Ref<BookPoints.Point, Book>,
    override val page: Ref<PagePoints.Point, ConnectablePage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val leadsTo: Ref<InletTargets.Inlet, Element>,
    val replaced: List<ReplacedInput> = emptyList(),
) : Point

/**
 * Links can still fill in the input with the id [was], which was called [name] and of this [type]. They now fill in the one
 * with the id [now], or nothing while the inlet leads to nothing that asks for the same.
 */
@TypewriterType(id = "0b9d4e6172fc4835ae50c3d81f7b62e4")
data class ReplacedInput(
    val was: String,
    val name: String,
    val type: Type,
    val now: String? = null,
)

/**
 * What leads here goes on behind each use in its own way, so a use has one field for each outlet of its book. On a page that
 * chains run through it [gives] what the links into it fill in. With [required] a use has to connect something.
 *
 * What a use connects is what an entry of the book could have there: [connects] is the type of the field that holds the first
 * link into this outlet. It is null while nothing leads here, and a use then has no field for it either.
 */
@TypewriterType(id = "e25a8c3f9b7040d1b6f41d0e85c7293a")
@TypewriterDisplay(name = "Outlet", icon = "material-symbols:logout", color = "#009688")
data class Outlet(
    override val book: Ref<BookPoints.Point, Book>,
    override val page: Ref<PagePoints.Point, ConnectablePage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val gives: List<Parameter> = listOf(Parameter("protagonist", Type(ProtagonistDefinition.id.use()))),
    val connects: Type? = null,
    val required: Boolean = false,
) : Point

/** One use of a [Reusable] [book], which makes a copy of everything in it. */
@TypewriterRecordContract
interface BookUse : Entry {
    val book: Ref<BookUses.Use, Book>
}

/** Declares [BookUse] here, where the relation needs it, since the entry that is one lives in the engine. */
@TypewriterTypeImports(BookUse::class)
private object BookUseTypes

@ReferenceContract("27f5c0e8a91b4d6393b87e1f5ad4c062")
interface BookUsesContract {
    interface Use : Many<BookUse>

    interface Book : One<com.typewritermc.library.Book>
}

@ReferenceContract("6e0f3b9ad2c5471884f7a1c05e9d36b2")
interface BookPointsContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Book : One<com.typewritermc.library.Book>

    @DeletionPolicy(RelationDeletePolicy.CLEAR)
    interface Point : Many<com.typewritermc.library.Point>
}

@ReferenceContract("b81d27f64ec0493fa95c60e3d7a1f248")
interface PagePointsContract {
    interface Point : Many<com.typewritermc.library.Point>

    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Page : One<ConnectablePage>
}

@ReferenceContract("1c5e9f8207db46a3b2e870d4c36f5a19")
interface InletTargetsContract {
    interface Inlet : Many<com.typewritermc.library.Inlet>

    interface Target : One<Element>
}

@ReferenceContract("94a7d0c3e61f42b58d3b5f17a0e9c286")
interface BookFillsContract {
    interface Book : Many<com.typewritermc.library.Book>

    @DeletionPolicy(RelationDeletePolicy.REMOVE_ITEM)
    interface Entry : Many<Fillable>
}

@ReferenceContract("d3f06b1e85a9471c960e7c2d4fb8a573")
interface BookShowsContract {
    interface Book : Many<com.typewritermc.library.Book>

    interface Entry : Many<Shareable>
}
