@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.expression.input
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.expression.portableLiteral
import com.typewritermc.expression.shortcuts.isNotEmpty
import com.typewritermc.library.Book
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookExpressions
import com.typewritermc.library.BookExpressionsFactory
import com.typewritermc.library.BookFields
import com.typewritermc.library.wrappedChild
import com.typewritermc.testkit.elementsOf
import com.typewritermc.types.listValue
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.template
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ScalarKind
import kotlin.time.Duration.Companion.milliseconds

private typealias Search = SearchProviderSpec<String, String>

/** A decoration a projected search refuses, with the exact [reason] its author sees. */
private class ForbiddenDecoration(
    val name: String,
    val reason: String,
    val decorate: Search.() -> Search,
)

/** A search authors may write, with the [outline] of the provider the panel receives. */
private class AllowedSearch(
    val case: String,
    val outline: String,
    val search: SearchSources.() -> Search,
)

/*
 * The realm finds and ranks the rows of a projected collection. A search over one may be narrowed and arranged, but
 * never ranked or cached again, while the searches merged beside it keep every decoration.
 */
val ProjectedSearchTest by testSuite {
    val titles: CollectionSource<String, String> =
        collectionProjection<Book, String, BookExpressions>(
            "titles",
            BookDefinition.id.namedTemplate(),
            ScalarKind.TEXT.template,
            BookExpressionsFactory,
        ) { content(BookFields.title) }
            .projectedCollectionSource(key = { row.orElse(literal("untitled")) })
    val suppliedRows = collectionSource<String, String>("supplied", ScalarKind.TEXT.template) { key(row) }
    val titled = rowPredicate<String>(input<String>(titles.rowBinding).orElse(literal("")).isNotEmpty())

    val suggestions =
        portableLiteral<List<String>>(
            DataValue.listValue(listOf(ListItem(id = ItemId(value = "a"), value = DataValue.StringValueWrapper("a")))),
        )

    fun SearchSources.projected(): Search = collection(titles, where = titled)

    fun SearchSources.static(): Search = staticValues(suggestions) { it }

    fun SearchSources.http(): Search =
        httpJson({ it }) {
            uri(literal("https://example.com"))
            result("items", ScalarKind.TEXT.template)
        }

    fun Search.ranked(): Search = rank { field(row) }

    fun Search.cached(): Search = cache(capacity = 10, retainStaleResults = false)

    fun Search.arranged(): Search =
        gate(literal(true))
            .debounce(50.milliseconds)
            .limit(literal(20))
            .distinct()
            .history("titles", literal("Recent"), capacity = 5)
            .section("titles", literal("Titles"))

    val forbidden =
        listOf(
            ForbiddenDecoration(
                "ranking",
                "A search over the projected collection titles cannot use rank, because the realm already ranks all of its rows. " +
                    "Remove rank, or rank only the other searches before merging them.",
            ) { ranked() },
            ForbiddenDecoration(
                "caching",
                "A search over the projected collection titles cannot use cache, because cached rows would miss later edits. " +
                    "Remove cache, or cache only the other searches before merging them.",
            ) { cached() },
        )
    val projectedSearches =
        mapOf<String, SearchSources.() -> Search>(
            "a projected search" to { collection(titles) },
            "a projected search with a where" to { projected() },
            "a projected search with other decorations" to { projected().arranged() },
            "a merge with a projected search" to { merge(static(), projected()) },
            "a merge with a decorated projected search" to { merge(static(), projected().arranged()) },
            "a decorated merge with a projected search" to { merge(projected(), static()).arranged() },
            "a merge inside a merge with a projected search" to { merge(http(), merge(static(), projected()).distinct()) },
        )
    for (decoration in forbidden) {
        for ((case, search) in projectedSearches) {
            test("${decoration.name} $case is refused where it is written") {
                val written = SearchSources.search()

                shouldThrow<IllegalArgumentException> { decoration.decorate(written) }.message shouldBe decoration.reason
            }
        }
    }

    listOf(
        AllowedSearch(
            "a projected search keeps the decorations that arrange it",
            "Section(History(Distinct(Limit(Debounce(Gate(Collection))))))",
        ) { projected().arranged() },
        AllowedSearch(
            "searches merged beside a projected search keep their own ranking and caching",
            "Distinct(Merge(Collection, Cache(Rank(StaticValues)), Rank(Cache(HttpJson))))",
        ) { merge(projected(), static().ranked().cached(), http().cached().ranked()).distinct() },
        AllowedSearch(
            "a merge without a projected search can be ranked and cached",
            "Cache(Rank(Merge(StaticValues, HttpJson, Collection)))",
        ) { merge(static(), http(), collection(suppliedRows)).ranked().cached() },
        AllowedSearch(
            "a search over supplied rows can be ranked and cached",
            "Cache(Rank(Collection))",
        ) { collection(suppliedRows).ranked().cached() },
    ).forEach { allowed ->
        test(allowed.case) {
            lowered(allowed.search).outline() shouldBe allowed.outline
        }
    }

    test("a where on a projected search reaches the panel with the search") {
        val collection = lowered { projected() } as SearchProvider.CollectionWrapper

        collection.value.sourceId shouldBe "titles"
        collection.value.where.shouldNotBeNull()
    }
}

/** The provider a search input sends to the panel for [search]. */
private fun lowered(search: SearchSources.() -> Search): SearchProvider =
    PresentationDataFixture
        .build { title ->
            title {
                searchInput<String, String> {
                    provider(sources.search())
                    result {
                        selectedValue(row)
                        presentation { text(row) }
                    }
                }
            }
        }.layout
        .elementsOf<PresentationElement.SearchInputWrapper>()
        .single()
        .value.provider

/** The nesting of this provider by kind, outermost first. */
private fun SearchProvider.outline(): String {
    val kind = this::class.simpleName.orEmpty().removeSuffix("Wrapper")
    val children = (this as? SearchProvider.MergeWrapper)?.value?.children ?: listOfNotNull(wrappedChild())
    return if (children.isEmpty()) kind else children.joinToString(prefix = "$kind(", postfix = ")") { it.outline() }
}
