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
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.searches.Filter
import com.typewritermc.searches.SavedSearch
import com.typewritermc.searches.filter
import com.typewritermc.searches.name
import com.typewritermc.searches.savedSearch
import com.typewritermc.searches.savedSearches
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.QUEST_STATES_RELATION_ID
import com.typewritermc.testing.routes.QuestDefinition
import com.typewritermc.testing.routes.name
import com.typewritermc.testing.routes.quest
import com.typewritermc.testing.routes.questBoard
import com.typewritermc.testing.routes.questState
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.canonicalText
import com.typewritermc.types.endpointId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.catalog.EndpointSlot
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.resource_id.ResourceId

private fun firstEnd(relation: String) = RelationId(value = relation).endpointId(EndpointSlot.FIRST).value

private fun tagged(tag: SetupHandle<Resource>) =
    Filter.Linked(Ref(tag.id), ends = listOf(firstEnd(BOOK_TAGS_RELATION_ID)), through = listOf(firstEnd(TAG_PARENTS_RELATION_ID)))

private fun saved(search: SetupHandle<SavedSearch>) = Filter.Saved(Ref(search.id))

private val ANY_BOOK = Filter.OfType(BookDefinition.id.canonicalText)

/** Four books, and the searches a library would use as its shelves. */
private class SavedShelves(
    val quest: ResourceId,
    val books: ResourceId,
    val quests: ResourceId,
    val finished: ResourceId,
    val either: ResourceId,
    val unfiled: ResourceId,
)

private val shelves =
    setup("shelves") {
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
            books.book("tagged") {
                title("Tagged")
                this.tags = setOf(quest)
            }
            books.book("sided") {
                title("Sided")
                this.tags = setOf(side)
            }
            books.book("drafted") {
                title("Drafted")
                this.tags = setOf(quest, draft)
            }
            books.book("plain") { title("Plain") }
        }
        savedSearches {
            val books =
                searches.savedSearch("books") {
                    name("Books")
                    filter(ANY_BOOK)
                }
            val quests =
                searches.savedSearch("quests") {
                    name("Quests")
                    filter(tagged(quest))
                    narrows = books
                }
            val finished =
                searches.savedSearch("finished") {
                    name("Finished quests")
                    filter(Filter.Not(tagged(draft)))
                    narrows = quests
                }
            val either =
                searches.savedSearch("either") {
                    name("Draft or finished")
                    filter(Filter.AnyOf(listOf(tagged(draft), saved(finished))))
                }
            val unfiled =
                searches.savedSearch("unfiled") {
                    name("Unfiled")
                    filter(Filter.All(listOf(saved(books), Filter.Not(saved(quests)))))
                }
            SavedShelves(
                quest = quest.resource,
                books = books.resource,
                quests = quests.resource,
                finished = finished.resource,
                either = either.resource,
                unfiled = unfiled.resource,
            )
        }
    }

val SavedSearchRoutesTest by testSuite {
    test("a saved search finds what its filter does, inside of every search it narrows") {
        runTest {
            withSetup(shelves, catalog = routeFixtureCatalog) { shelves ->
                collectionReads { wire ->
                    val titles = titles("title")

                    suspend fun found(search: ResourceId) =
                        wire
                            .read(
                                readRequest(filter = ResourceFilter.SavedWrapper(search), limit = 200),
                            ).found.first
                            .mapTo(sortedSetOf(), titles::getValue)

                    found(shelves.books) shouldBe setOf("Tagged", "Sided", "Drafted", "Plain")
                    found(shelves.quests) shouldBe setOf("Tagged", "Sided", "Drafted")
                    found(shelves.finished) shouldBe setOf("Tagged", "Sided")
                    found(shelves.either) shouldBe setOf("Tagged", "Sided", "Drafted")
                    found(shelves.unfiled) shouldBe setOf("Plain")
                }
            }
        }
    }

    test("an unsaved change to a search counts everywhere it is used, and a loop finds nothing") {
        runTest {
            withSetup(shelves, catalog = routeFixtureCatalog) { shelves ->
                collectionReads { wire ->
                    val titles = titles("title")
                    val stored = views.read { it.resources }

                    suspend fun found(
                        search: ResourceId,
                        edited: Pair<ResourceId, ResourceId>,
                        field: String,
                    ): Set<String> {
                        val (target, source) = edited
                        val record = stored.getValue(target).with(field, stored.getValue(source).field(field)!!)
                        val request =
                            readRequest(filter = ResourceFilter.SavedWrapper(search), edited = mapOf(target to record), limit = 200)
                        return wire
                            .read(request)
                            .found.first
                            .mapTo(sortedSetOf(), titles::getValue)
                    }

                    // Quests now asks for "not Draft", so what is inside it changes too.
                    found(shelves.finished, shelves.quests to shelves.finished, "filter") shouldBe setOf("Tagged", "Sided", "Plain")
                    // Quests is now inside of itself.
                    found(shelves.quests, shelves.quests to shelves.finished, "narrows") shouldBe emptySet()
                    found(shelves.finished, shelves.quests to shelves.finished, "narrows") shouldBe emptySet()
                    found(shelves.books, shelves.quests to shelves.finished, "narrows") shouldBe
                        setOf("Tagged", "Sided", "Drafted", "Plain")
                }
            }
        }
    }

    test("what is no saved search finds nothing") {
        runTest {
            withSetup(shelves, catalog = routeFixtureCatalog) { shelves ->
                collectionReads { wire ->
                    listOf(shelves.quest, ResourceId(value = "gone")).forEach { other ->
                        withClue(other) {
                            wire.read(readRequest(filter = ResourceFilter.SavedWrapper(other))).found shouldBe (emptyList<String>() to 0)
                        }
                    }
                }
            }
        }
    }

    test("a deleted tag empties only the part that looked for it, and the search says so") {
        runTest {
            withSetup(shelves, catalog = routeFixtureCatalog) { shelves ->
                warningsOn(shelves.quests) shouldBe emptyList()
                commit(EditIntent.createDeleteResource(id = shelves.quest)).shouldBeCommitted()

                warningsOn(shelves.quests) shouldBe
                    listOf("This search looks for something that no longer exists. That part finds nothing.")
                warningsOn(shelves.finished) shouldBe emptyList()
                collectionReads { wire ->
                    wire.read(readRequest(filter = ResourceFilter.SavedWrapper(shelves.quests))).found.second shouldBe 0
                    wire.read(readRequest(filter = ResourceFilter.SavedWrapper(shelves.unfiled))).found.second shouldBe 4
                }
            }
        }
    }

    test("a quest board, which knows no books or tags, finds its quests the same way") {
        val board =
            setup("board") {
                val open =
                    questBoard {
                        val open = states.questState("open") { name("Open") }
                        val done = states.questState("done") { name("Done") }
                        quests.quest("harvest") {
                            name("Harvest")
                            state = open
                        }
                        quests.quest("dragon") {
                            name("Dragon")
                            state = done
                        }
                        quests.quest("lost") { name("Lost") }
                        open
                    }
                savedSearches {
                    val everyQuest = searches.savedSearch("quests") { filter(Filter.OfType(QuestDefinition.id.canonicalText)) }
                    val isOpen = Filter.Linked(Ref(open.id), ends = listOf(firstEnd(QUEST_STATES_RELATION_ID)))
                    val inOpen =
                        searches.savedSearch("open") {
                            filter(isOpen)
                            narrows = everyQuest
                        }
                    val elsewhere =
                        searches.savedSearch("elsewhere") {
                            filter(Filter.Not(isOpen))
                            narrows = everyQuest
                        }
                    inOpen.resource to elsewhere.resource
                }
            }
        runTest {
            withSetup(board, catalog = routeFixtureCatalog) { (open, elsewhere) ->
                collectionReads { wire ->
                    val names = titles("name")

                    suspend fun found(search: ResourceId) =
                        wire
                            .read(
                                readRequest(filter = ResourceFilter.SavedWrapper(search), limit = 200),
                            ).found.first
                            .mapTo(sortedSetOf(), names::getValue)

                    found(open) shouldBe setOf("Harvest")
                    found(elsewhere) shouldBe setOf("Dragon", "Lost")
                }
            }
        }
    }
}

/** The text every resource holds in [field], by its id. */
private suspend fun RealmFixture.titles(field: String): Map<String, String> =
    views.read { view ->
        view.resources.entries
            .mapNotNull { (id, record) ->
                (record.field(field) as? DataValue.StringValueWrapper)?.let { id.value to it.value }
            }.toMap()
    }
