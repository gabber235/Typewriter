package com.typewritermc.realm.routes

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.operations.MoveToOwner
import com.typewritermc.realm.collection.Thing
import com.typewritermc.realm.collection.records
import com.typewritermc.realm.edit.MANY_FIRST
import com.typewritermc.realm.edit.linkItems
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.search.Note
import com.typewritermc.realm.search.QUEST_NOTE
import com.typewritermc.realm.search.noteCatalog
import com.typewritermc.realm.search.records
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.fixtureGraphEntry
import com.typewritermc.testing.routes.fixtureGraphPage
import com.typewritermc.testing.routes.fixtureTimelinePage
import com.typewritermc.testing.routes.name
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.collection.ResourceCollection
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId

/*
 * A read can ask about resources by ID. It then answers which of exactly those its source has, under every other
 * restriction of the read, and never what they own.
 */
val AmongReadRoutesTest by testSuite {
    fun ids(vararg ids: String) = ids.map { ResourceId(value = it) }
    val nothing = emptyList<String>() to 0

    test("only the asked resources are searched, ranked and counted, before the range and with unsaved edits") {
        val pack = (0 until 150).associate { "a-%03d".format(it) to Note("Dragon $it") }
        val others =
            mapOf("m-red" to Note("Red Dragon"), "x-gone" to Note("Dragon"), "z-exact" to Note("Dragon"), "goblin" to Note("Goblin"))
        withCollectionReads(noteCatalog, (pack + others).records()) { wire ->
            val asked = ids("m-red", "goblin", "a-120", "never-saved", "x-gone", "new", "z-exact", "z-exact")

            fun dragons(
                from: Int,
                limit: Int,
            ) = readRequest(
                search = "dragon",
                edited = mapOf("new" to Note("Old dragon"), "goblin" to Note("Dragon rider")).records(),
                removed = ids("x-gone").toSet(),
                from = from,
                limit = limit,
                among = asked,
            )

            wire.read(dragons(from = 0, limit = 2)).found shouldBe (listOf("z-exact", "a-120") to 5)
            wire.read(dragons(from = 2, limit = 10)).found shouldBe (listOf("goblin", "new", "m-red") to 5)
            wire.read(readRequest(among = asked)).found shouldBe (listOf("a-120", "goblin", "m-red", "x-gone", "z-exact") to 5)
        }
    }

    test("no restriction reads every resource, and an empty one reads none") {
        withCollectionReads(noteCatalog, mapOf("castle" to Note("Castle"), "dragon" to Note("Dragon")).records()) { wire ->
            wire.read(readRequest(among = null)).found shouldBe (listOf("castle", "dragon") to 2)
            wire.read(readRequest(among = emptyList())).found shouldBe nothing
            wire.read(readRequest(search = "dragon", among = emptyList())).found shouldBe nothing
        }
    }

    test("an asked resource still has to be of the type the read restricts to") {
        val notes = mapOf("plain" to Note("Plain"), "quest" to Note("Quest", quest = true), "other" to Note("Other", quest = true))
        withCollectionReads(noteCatalog, notes.records()) { wire ->
            val quests = CollectionReadSource.ResourcesWrapper(ResourceCollection.partial(roots = listOf(QUEST_NOTE)))

            wire.read(readRequest(source = quests, among = ids("plain", "quest"))).found shouldBe (listOf("quest") to 1)
        }
    }

    test("of the asked link targets only the legal ones a creator can choose are found") {
        fun linksTo(target: String) = node(manyFirst = linkItems(MANY_FIRST, ResourceId(value = target)), label = "open")
        val saved: Map<ResourceId, AuthoringRecord> =
            mapOf(
                "root" to linksTo("middle"),
                "middle" to linksTo("leaf"),
                "leaf" to node(label = "open"),
                "shut" to node(label = "shut"),
                "other" to node(label = "open"),
            ).mapKeys { (id, _) -> ResourceId(value = id) }
        withCollectionReads(linkTargetCatalog, saved) { wire ->
            val link = newItem(ResourceId(value = "middle"), "manyFirst")
            val choosable = linkTargets(link, nodeCollection(PresentationRole.INSPECTOR))
            val asked = ids("root", "middle", "shut", "leaf")

            wire.read(readRequest(source = linkTargets(link), among = asked)).found shouldBe (listOf("leaf", "shut") to 2)
            wire.read(readRequest(source = linkTargets(link), among = asked, from = 1, limit = 1)).found shouldBe (listOf("shut") to 2)
            wire.read(readRequest(search = "open", source = linkTargets(link), among = asked)).found shouldBe (listOf("leaf") to 1)
            wire.read(readRequest(source = choosable, among = asked)).found shouldBe (listOf("leaf") to 1)
            wire
                .read(readRequest(source = choosable, among = asked, edited = mapOf(ResourceId(value = "root") to node(label = "open"))))
                .found shouldBe (listOf("leaf", "root") to 2)
            wire.read(readRequest(source = choosable, among = emptyList())).found shouldBe nothing
        }
    }

    test("rows of a projected collection are asked for by the resource behind them, whatever their key is") {
        val things =
            mapOf("2" to Thing("Alpha", 1), "1" to Thing("Beta", 1), "hidden" to Thing("Gamma", 0), "Alpha" to Thing("Zeta", 1))
        withCollectionReads(projectedCatalog, things.records()) { wire ->
            wire.read(readRequest(source = projected("names"), among = ids("1", "2", "hidden"))).found shouldBe
                (listOf("Alpha", "Beta") to 2)
            wire.read(readRequest(source = projected("names"), among = ids("Alpha"))).found shouldBe (listOf("Zeta") to 1)
            wire.read(readRequest(search = "beta", source = projected("names"), among = ids("2"))).found shouldBe nothing

            val later = projected("things", afterTyped, TYPED to holding("Alpha"))
            wire.read(readRequest(source = later, among = ids("1", "2", "hidden"))).found shouldBe (listOf("1") to 1)
            wire.read(readRequest(source = later, among = emptyList())).found shouldBe nothing
        }
    }

    test("asking for an owner finds neither what it owns nor what the read or the operation leaves out") {
        val shelf =
            setup("among-pages") {
                library {
                    books.book("book") {
                        val entry =
                            pages.fixtureGraphPage("graph") {
                                name("Page 0")
                                elements.fixtureGraphEntry("entry") { placement = GraphPlacement() }
                            }
                        val harbor =
                            pages.fixtureTimelinePage("harbor") {
                                name("Harbor")
                                handle
                            }
                        val castle =
                            pages.fixtureGraphPage("castle") {
                                name("Castle")
                                handle
                            }
                        listOf(handle.resource, entry.resource, harbor.resource, castle.resource)
                    }
                }
            }
        runTest {
            withSetup(shelf, catalog = routeFixtureCatalog) { (book, entry, harbor, castle) ->
                collectionReads { wire ->
                    wire.read(readRequest(among = listOf(book))).found shouldBe (listOf(book.value) to 1)
                    val inHarbor = CollectionReadSource.ResourcesWrapper(ResourceCollection.partial(contexts = listOf(harbor)))
                    wire.read(readRequest(source = inHarbor, among = listOf(book, entry, harbor))).found shouldBe
                        (listOf(harbor.value) to 1)

                    val moves = operations.candidates(operations.operation(MoveToOwner), "destination", entry)
                    wire.read(readRequest(source = moves, among = listOf(harbor, book, entry, castle))).found shouldBe
                        (listOf(castle.value, harbor.value) to 2)
                    wire.read(readRequest(source = moves, among = listOf(harbor, entry))).found shouldBe (listOf(harbor.value) to 1)
                    wire.read(readRequest(search = "castle", source = moves, among = listOf(harbor))).found shouldBe nothing
                    wire.read(readRequest(source = moves, among = emptyList())).found shouldBe nothing
                }
            }
        }
    }

    test("too many or nameless resources are refused, and asking for none does not hide another reason") {
        withCollectionReads(noteCatalog, mapOf("dragon" to Note("Dragon")).records()) { wire ->
            val most = (0 until 199).map { ResourceId(value = "unknown-$it") } + ResourceId(value = "dragon")
            wire.read(readRequest(among = most)).found shouldBe (listOf("dragon") to 1)

            val unpublished = projected("things")
            mapOf(
                readRequest(among = most + ResourceId(value = "one-more")) to "at most 200 resources",
                readRequest(among = ids("dragon", " ")) to "must not be blank",
                readRequest(source = unpublished, among = emptyList()) to "publishes no collection things",
            ).forEach { (request, reason) ->
                withClue(reason) {
                    wire
                        .read(request)
                        .shouldBeInstanceOf<ReadCollectionResponse.InvalidErrorWrapper>()
                        .value.diagnostics
                        .single()
                        .message shouldContain reason
                }
            }
        }
    }
}
