package com.typewritermc.realm.routes

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.with
import com.typewritermc.library.BOOK_TAGS_RELATION_ID
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.TAG_PARENTS_RELATION_ID
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.library.title
import com.typewritermc.realm.edit.HOLDER
import com.typewritermc.realm.edit.MANY_FIRST
import com.typewritermc.realm.edit.PAIR_FIRST
import com.typewritermc.realm.edit.holder
import com.typewritermc.realm.edit.link
import com.typewritermc.realm.edit.linkItems
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.fixtureTimelinePage
import com.typewritermc.testing.routes.name
import com.typewritermc.types.endpointId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.catalog.EndpointSlot
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.collection.ResourceLinkFilter
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId

private fun type(definition: TypeDefinitionId) = ResourceFilter.TypeWrapper(definition)

private fun within(resource: ResourceId) = ResourceFilter.WithinWrapper(resource)

private fun all(vararg filters: ResourceFilter) = ResourceFilter.AllWrapper(filters.toList())

private fun any(vararg filters: ResourceFilter) = ResourceFilter.AnyWrapper(filters.toList())

private fun not(filter: ResourceFilter) = ResourceFilter.createNot(filter = filter)

private fun links(
    target: ResourceId,
    vararg ends: EndpointId,
    through: List<EndpointId> = emptyList(),
) = ResourceFilter.LinksWrapper(ResourceLinkFilter(ends = ends.toList(), target = target, through = through))

/** Books by their tags: "side" is a child of "quest". The page is in the book "tagged". */
private class TaggedBooks(
    val quest: ResourceId,
    val side: ResourceId,
    val draft: ResourceId,
    val tagged: ResourceId,
    val sided: ResourceId,
    val drafted: ResourceId,
    val plain: ResourceId,
    val page: ResourceId,
) {
    fun namesOf(ids: List<String>): Set<String> {
        val names =
            mapOf(
                quest to "quest",
                side to "side",
                draft to "draft",
                tagged to "tagged",
                sided to "sided",
                drafted to "drafted",
                plain to "plain",
                page to "page",
            ).mapKeys { it.key.value }
        return ids.mapNotNullTo(linkedSetOf(), names::get)
    }
}

private val books =
    setup("tagged-books") {
        val (quest, side, draft) =
            taxonomy {
                val quest =
                    tags.tag("quest") {
                        placement = GraphPlacement()
                        name("Quest")
                        handle
                    }
                val side =
                    tags.tag("side") {
                        placement = GraphPlacement()
                        name("Side quest")
                        parents = setOf(quest)
                        handle
                    }
                val draft =
                    tags.tag("draft") {
                        placement = GraphPlacement()
                        name("Draft")
                        handle
                    }
                Triple(quest, side, draft)
            }
        library {
            val (tagged, page) =
                books.book("tagged") {
                    title("Tagged")
                    this.tags = setOf(quest)
                    val page =
                        pages.fixtureTimelinePage("page") {
                            name("Page")
                            handle
                        }
                    handle to page
                }
            val sided =
                books.book("sided") {
                    title("Sided")
                    this.tags = setOf(side)
                    handle
                }
            val drafted =
                books.book("drafted") {
                    title("Drafted")
                    this.tags = setOf(quest, draft)
                    handle
                }
            val plain =
                books.book("plain") {
                    title("Plain")
                    handle
                }
            TaggedBooks(
                quest = quest.resource,
                side = side.resource,
                draft = draft.resource,
                tagged = tagged.resource,
                sided = sided.resource,
                drafted = drafted.resource,
                plain = plain.resource,
                page = page.resource,
            )
        }
    }

private val BOOK_TAG = RelationId(value = BOOK_TAGS_RELATION_ID).endpointId(EndpointSlot.FIRST)
private val TAG_CHILD = RelationId(value = TAG_PARENTS_RELATION_ID).endpointId(EndpointSlot.FIRST)

/** What `tag:` means in the search bar. */
private fun tagged(tag: ResourceId) = links(tag, BOOK_TAG, through = listOf(TAG_CHILD))

/** This record with [field] as [other] has it. */
private fun AuthoringRecord.withFieldOf(
    other: AuthoringRecord,
    field: String,
): AuthoringRecord = other.field(field)?.let { with(field, it) } ?: copy(fields = fields.filter { it.name != field })

private fun withTaggedBooks(test: suspend RealmFixture.(TaggedBooks, suspend (ResourceFilter) -> Set<String>) -> Unit) =
    runTest {
        withSetup(books, catalog = routeFixtureCatalog) { books ->
            collectionReads { wire ->
                test(books) { filter -> books.namesOf(wire.read(readRequest(filter = filter, limit = 200)).found.first) }
            }
        }
    }

val FilterReadRoutesTest by testSuite {
    val everything = setOf("quest", "side", "draft", "tagged", "sided", "drafted", "plain", "page")

    test("a tag finds the books with it or with a tag below it, and an exact link only its own books") {
        withTaggedBooks { books, found ->
            found(tagged(books.quest)) shouldBe setOf("tagged", "sided", "drafted")
            found(tagged(books.side)) shouldBe setOf("sided")
            found(links(books.quest, BOOK_TAG)) shouldBe setOf("tagged", "drafted")
        }
    }

    test("and, or and not combine every kind of filter") {
        withTaggedBooks { books, found ->
            val book = type(BookDefinition.id)
            found(all(book, any(tagged(books.quest)), not(any(tagged(books.draft))))) shouldBe setOf("tagged", "sided")
            found(not(book)) shouldBe setOf("quest", "side", "draft", "page")
            found(any(within(books.tagged), within(books.plain))) shouldBe setOf("tagged", "page", "plain")
            found(all(within(books.tagged), not(book))) shouldBe setOf("page")
            found(not(not(book))) shouldBe setOf("tagged", "sided", "drafted", "plain")
            found(all()) shouldBe everything
            found(any()) shouldBe emptySet()
        }
    }

    test("a filter judges unsaved edits before the search, the total and the range") {
        runTest {
            withSetup(books, catalog = routeFixtureCatalog) { books ->
                collectionReads { wire ->
                    val saved = views.read { it.resources }

                    fun ResourceId.withFieldOf(
                        other: ResourceId,
                        field: String,
                    ) = this to saved.getValue(this).withFieldOf(saved.getValue(other), field)
                    val inQuest = tagged(books.quest)
                    val retagged =
                        readRequest(
                            filter = inQuest,
                            edited =
                                mapOf(
                                    books.plain.withFieldOf(books.tagged, "tags"),
                                    books.tagged.withFieldOf(books.plain, "tags"),
                                ),
                            limit = 200,
                        )
                    books.namesOf(wire.read(retagged).found.first) shouldBe setOf("plain", "sided", "drafted")
                    books.namesOf(wire.read(retagged.copy(context = readRequest().context)).found.first) shouldBe
                        setOf("tagged", "sided", "drafted")

                    // Side quest leaves Quest, so its book does too.
                    val apart =
                        readRequest(filter = inQuest, edited = mapOf(books.side.withFieldOf(books.draft, "parents")), limit = 200)
                    books.namesOf(wire.read(apart).found.first) shouldBe setOf("tagged", "drafted")

                    wire.read(readRequest(search = "sided", filter = inQuest)).found shouldBe (listOf(books.sided.value) to 1)
                    val second = wire.read(readRequest(filter = inQuest, from = 1, limit = 1)).found
                    second.first.size shouldBe 1
                    second.second shouldBe 3
                }
            }
        }
    }

    test("what nobody has matches nothing, so without it everything stays") {
        val gone = ResourceId(value = "gone")
        withTaggedBooks { books, found ->
            listOf(
                tagged(gone),
                within(gone),
                type(HOLDER),
                links(books.quest, EndpointId(value = "gone:first")),
                links(books.quest),
            ).forEach { nothing ->
                withClue(nothing) {
                    found(nothing) shouldBe emptySet()
                    found(not(nothing)) shouldBe everything
                }
            }
        }
    }

    test("a tag deleted in an unsaved edit no longer finds its books") {
        runTest {
            withSetup(books, catalog = routeFixtureCatalog) { books ->
                collectionReads { wire ->
                    suspend fun found(filter: ResourceFilter) =
                        books.namesOf(wire.read(readRequest(filter = filter, removed = setOf(books.draft), limit = 200)).found.first)

                    found(tagged(books.draft)) shouldBe emptySet()
                    found(all(type(BookDefinition.id), not(tagged(books.draft)))) shouldBe setOf("tagged", "sided", "drafted", "plain")
                }
            }
        }
    }

    test("two links of one type to one type are told apart, or taken together") {
        val keeper = ResourceId(value = "keeper")
        val saved =
            mapOf(
                keeper to holder(),
                ResourceId(value = "given") to node(first = link(PAIR_FIRST, keeper)),
                ResourceId(value = "received") to node(manyFirst = linkItems(MANY_FIRST, keeper)),
                ResourceId(value = "neither") to node(),
            )
        withCollectionReads(linkTargetCatalog, saved) { wire ->
            wire.read(readRequest(filter = links(keeper, PAIR_FIRST))).found shouldBe (listOf("given") to 1)
            wire.read(readRequest(filter = links(keeper, MANY_FIRST))).found shouldBe (listOf("received") to 1)
            wire.read(readRequest(filter = links(keeper, PAIR_FIRST, MANY_FIRST))).found shouldBe (listOf("given", "received") to 2)
        }
    }

    test("a filter narrows a link picker and the resources a read names") {
        val saved = mapOf("a" to node(), "b" to node(), "keeper" to holder()).mapKeys { ResourceId(value = it.key) }
        withCollectionReads(linkTargetCatalog, saved) { wire ->
            val targets = linkTargets(newItem(ResourceId(value = "a"), "manyFirst"))
            wire.read(readRequest(source = targets)).found shouldBe (listOf("b", "keeper") to 2)
            wire.read(readRequest(source = targets, filter = type(HOLDER))).found shouldBe (listOf("keeper") to 1)
            wire.read(readRequest(filter = not(type(HOLDER)), among = listOf(ResourceId(value = "b")))).found shouldBe (listOf("b") to 1)
        }
    }

    test("a filter past the limits is refused, and one at the limits answers") {
        fun nested(levels: Int) = (1 until levels).fold(all()) { filter: ResourceFilter, _ -> all(filter) }
        withCollectionReads(linkTargetCatalog, mapOf(ResourceId(value = "a") to node())) { wire ->
            wire.read(readRequest(filter = nested(16))).found shouldBe (listOf("a") to 1)
            wire.read(readRequest(filter = any(*Array(499) { all() }))).found shouldBe (listOf("a") to 1)
            mapOf(
                nested(17) to "at most 16 levels",
                nested(400) to "at most 16 levels",
                any(*Array(500) { all() }) to "at most 500 parts",
                links(ResourceId(value = "a"), *Array(500) { MANY_FIRST }) to "at most 500 parts",
                ResourceFilter.UNKNOWN to "unknown kind",
            ).forEach { (filter, reason) ->
                withClue(reason) {
                    val refused =
                        wire
                            .read(readRequest(filter = filter, among = emptyList()))
                            .shouldBeInstanceOf<ReadCollectionResponse.InvalidErrorWrapper>()
                    refused.value.diagnostics
                        .single()
                        .message shouldContain reason
                }
            }
        }
    }
}
