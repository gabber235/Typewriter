package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.edit.isWithin
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.library.Book
import com.typewritermc.library.BookPoints
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUses
import com.typewritermc.library.Outlet
import com.typewritermc.realm.authoring.BooksAround
import com.typewritermc.realm.authoring.BorderProblem
import com.typewritermc.realm.authoring.OwnerOf
import com.typewritermc.realm.authoring.PageTypesToUseOn
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.bookOf
import com.typewritermc.realm.authoring.borderProblems
import com.typewritermc.realm.authoring.isReused
import com.typewritermc.realm.authoring.targets
import com.typewritermc.realm.authoring.titleOf
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** What is wrong with the use of a book [resource]: the book cannot be used here, or not on this page. */
internal data class UseFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val book = targets(resource, BookUses.id).singleOrNull() ?: return emptyList()
        val home = bookOf(resource) ?: return emptyList()
        val at = ValueLocation.of(resource).field(BookUse::book.name)
        val name = called(book)
        return when {
            bookRunningByItself(resource) != null -> {
                listOf(
                    ContentFinding(
                        code = "book_not_reusable",
                        message = "This uses $name, which runs by itself. Make that book reusable to use it here.",
                        at = at,
                        related = listOf(ValueLocation.of(book).field(Book::reuse.name)),
                    ),
                )
            }

            home == book || book in reads.read(BooksAround(home)) -> {
                listOf(ContentFinding("book_uses_itself", "This would put $name inside itself, without end.", at))
            }

            else -> {
                listOfNotNull(misplaced(book, name)) + unconnected(book)
            }
        }
    }

    context(reads: RealmReads)
    private fun misplaced(
        book: ResourceId,
        name: String,
    ): ContentFinding? {
        val page = reads.read(OwnerOf(resource)) ?: return null
        val type = tracked().configuredType(page) ?: return null
        if (type in reads.read(PageTypesToUseOn(book))) return null
        return ContentFinding(
            code = "use_out_of_place",
            message = "Nothing can connect to $name here, because it has no inlet or outlet on this kind of page.",
            at = ValueLocation.of(resource).field(BookUse::page.name),
        )
    }
}

/** The book that [use] is of when that book runs by itself, so nothing can use it. [UseFindings] says so at the use. */
context(reads: RealmReads)
internal fun bookRunningByItself(use: ResourceId): ResourceId? {
    if (bookOf(use) == null) return null
    return targets(use, BookUses.id).singleOrNull()?.takeUnless { isReused(it) }
}

/**
 * One finding for each outlet of [book] that has to be connected and is left without anything. Where only one thing can hang,
 * the empty field already is unfinished.
 */
context(reads: RealmReads)
private fun UseFindings.unconnected(book: ResourceId): List<ContentFinding> =
    targets(book, BookPoints.id).mapNotNull { outlet ->
        val required = tracked().authoredValue(ValueLocation.of(outlet).field(Outlet::required.name)) as? Availability.Available
        if (required?.value != DataValue.BooleanWrapper(true)) return@mapNotNull null
        val at = ValueLocation.of(resource).field(USE_VALUES).field(outlet.value)
        val connected = (tracked().authoredValue(at) as? Availability.Available)?.value?.unwrapNamed()
        val several =
            when (connected) {
                is DataValue.ListValueWrapper -> connected.value.items
                is DataValue.SetValueWrapper -> connected.value.items
                else -> null
            }
        if (several?.isEmpty() != true) return@mapNotNull null
        ContentFinding("outlet_unconnected", "Connect something to `${nameOf(outlet)}`. ${called(book)} needs it.", at)
    }

/** One finding for each link of [resource] that goes through the border of a reusable book where it cannot. */
context(reads: RealmReads)
internal fun borderFindings(resource: ResourceId): List<ContentFinding> {
    val problems = borderProblems(resource).ifEmpty { return emptyList() }
    val sites = reads.read(FormulasOf(resource))
    return problems
        .map { problem ->
            val at = sites.firstOrNull { problem.at.isWithin(it.at) }?.at ?: problem.at
            when (problem) {
                is BorderProblem.Hidden -> {
                    ContentFinding(
                        code = "hidden_in_book",
                        message = "This uses something that ${called(problem.book)} keeps to itself. Show it there to use it here.",
                        at = at,
                        related = listOf(ValueLocation.of(problem.book).field(Book::reuse.name)),
                    )
                }

                is BorderProblem.Outside -> {
                    ContentFinding("outside_book", "This can only be something in this book.", at)
                }
            }
        }.distinct()
}

context(reads: RealmReads)
private fun called(book: ResourceId): String = titleOf(book)?.let { "the book \"$it\"" } ?: "a book without a title"
