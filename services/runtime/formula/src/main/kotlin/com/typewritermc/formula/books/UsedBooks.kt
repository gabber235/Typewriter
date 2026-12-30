package com.typewritermc.formula.books

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.elements.Element
import com.typewritermc.formula.chain.ListedParameter
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.library.BOOK_IN_USE
import com.typewritermc.library.Book
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.Reusable
import com.typewritermc.library.UsedBookDefinition
import com.typewritermc.library.nameOfUse
import com.typewritermc.stored.OF_USE
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.field
import com.typewritermc.types.named
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** What every use of [book] is in a formula. It belongs to the book, so uses of one book fit in one list. */
fun usedBookType(book: ResourceId): TypeUse = UsedBookDefinition.id.use(listOf(TypeDefinitionId.derived(book, BOOK_IN_USE).use()))

/** The book a value of [type] is a use of, or null when it is no use. */
fun bookOfUse(type: TypeUse): ResourceId? =
    type.named
        ?.takeIf { it.definition == UsedBookDefinition.id }
        ?.arguments
        ?.singleOrNull()
        ?.named
        ?.definition
        ?.contentOwner()

/**
 * Whether [resource] is a book that only runs where another book uses it. Whoever asks this of the owners of something reads
 * nothing else of them, so their titles and contents can change without a rerun.
 */
data class IsReused(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, Boolean> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Boolean = valuesOf(reads).isReusable(resource)
}

/**
 * Whether [resource] is a reusable book. It reads that one field: a whole page or book as what a formula depends on would
 * check every formula in it again with each element that comes or goes.
 */
internal fun ValueReads.isReusable(resource: ResourceId): Boolean = saysReusable(stored(resource, Book::reuse.name))

private fun ValueReads.stored(
    resource: ResourceId,
    field: String,
): DataValue? = (value(ValueLocation.of(resource).field(field)) as? Availability.Available)?.value

/** The reusable book that [resource] is a use of, or null when it is no use of one. */
internal fun ValueReads.bookUsedBy(resource: ResourceId): ResourceId? =
    resource
        .takeIf { isUse(it) }
        ?.let { stored(it, BookUse::book.name)?.unwrapNamed() as? DataValue.LinkWrapper }
        ?.value
        ?.target
        ?.resource
        ?.takeIf { isReusable(it) }

private fun ValueReads.isUse(resource: ResourceId): Boolean {
    val type = resourceType(resource)?.use?.named?.definition ?: return false
    return catalog.isNominalSubtype(type, BookUseDefinition.id)
}

/** What an event about something in a reusable book is given for the use it happened in. */
internal class GivenUse(
    val name: String,
    val book: ResourceId,
)

/** What an event about [variable] is given for the use it happened in, or null when that is in no reusable book. */
internal fun ValueReads.useOf(variable: ResourceId): GivenUse? {
    val owners = generateSequence(variable, ::owner).take(MAX_OWNERS).toList()
    val book = owners.lastOrNull { isReusable(it) } ?: return null
    val title = (stored(book, Book::title.name)?.unwrapNamed() as? DataValue.StringValueWrapper)?.value
    return title?.takeIf { it.isNotBlank() }?.let { GivenUse(nameOfUse(it), book) }
}

/**
 * Which use [variable] is of, as one more key of it for whatever [from] writes outside its reusable book. Null in that book,
 * where it is always the same use, and for a variable in no such book.
 */
context(reads: QueryReads<ValueSource>)
fun useAsKey(
    variable: ResourceId,
    from: ResourceId,
): ListedParameter? =
    valuesOf(reads)
        .useOf(variable)
        ?.takeIf { it.book !in reads.read(OwnerChain(from)) }
        ?.let { ListedParameter(OF_USE, it.name, usedBookType(it.book)) }

/** More than a book, its page and what is on that, so that broken owners which own each other still end. */
private const val MAX_OWNERS = 16

/** What the reusable [book] lets others see, by name. */
internal fun ValueReads.shownOf(book: ResourceId): Map<String, List<ResourceId>> {
    val reuse = stored(book, Book::reuse.name)?.takeIf(::saysReusable)?.unwrapNamed() as? DataValue.RecordWrapper
    val shown = reuse?.value?.field(Reusable::shown.name)?.unwrapNamed() as? DataValue.SetValueWrapper
    return shown
        ?.value
        ?.items
        .orEmpty()
        .mapNotNull { (it.value.unwrapNamed() as? DataValue.LinkWrapper)?.value?.target?.resource }
        .mapNotNull { entry -> nameOf(entry)?.let { it to entry } }
        .groupBy({ it.first }, { it.second })
}

private fun ValueReads.nameOf(entry: ResourceId): String? =
    (stored(entry, Element::name.name) as? DataValue.StringValueWrapper)?.value?.takeIf {
        it.isNotBlank()
    }
