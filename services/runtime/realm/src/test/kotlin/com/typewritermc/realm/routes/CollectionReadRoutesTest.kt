package com.typewritermc.realm.routes

import com.typewritermc.realm.search.Note
import com.typewritermc.realm.search.QUEST_NOTE
import com.typewritermc.realm.search.noteCatalog
import com.typewritermc.realm.search.records
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.types.namedUse
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.collection.CollectionReadRange
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.collection.ResourceCollection
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.kernel.v1.resource_id.ResourceId

val CollectionReadRoutesTest by testSuite {
    val notes = mapOf("castle" to Note("Castle", "guarded by a dragon"), "dragon" to Note("Dragon"), "goblin" to Note("Goblin"))

    test("a read finds the caller's unsaved edits, which no other caller sees") {
        withCollectionReads(noteCatalog, notes.records()) { wire ->
            val edited =
                readRequest(
                    search = "dragon",
                    edited = mapOf("goblin" to Note("Dragon Slayer"), "new" to Note("Red Dragon")).records(),
                    removed = setOf(ResourceId(value = "castle")),
                )

            wire.read(edited).found shouldBe (listOf("dragon", "goblin", "new") to 3)
            wire.read(readRequest(search = "dragon")).found shouldBe (listOf("dragon", "castle") to 2)
        }
    }

    test("ranges continue one another past a hundred rows, and each counts every row") {
        val many = (0 until 130).associate { "note-%03d".format(it) to Note("Quest $it", quest = true) } + ("plain" to Note("Quest log"))
        withCollectionReads(noteCatalog, many.records()) { wire ->
            val quests =
                CollectionReadSource.ResourcesWrapper(
                    ResourceCollection(contexts = emptyList(), roots = listOf(QUEST_NOTE), target = QUEST_NOTE.namedUse()),
                )
            val everything = wire.read(readRequest(search = "quest", source = quests, limit = 200)).found
            everything.first shouldHaveSize 130

            val ranges =
                listOf(0, 60, 120, 180).map { from ->
                    wire.read(readRequest(search = "quest", source = quests, from = from, limit = 60)).found
                }

            ranges.map { it.first.size } shouldBe listOf(60, 60, 10, 0)
            ranges.flatMap { it.first } shouldBe everything.first
            ranges.map { it.second }.distinct() shouldBe listOf(130)
        }
    }

    test("a read based on an earlier saved state is refused with the current observation") {
        withCollectionReads(noteCatalog, notes.records()) { wire ->
            val earlier = readRequest(edited = mapOf("goblin" to Note("Draft")).records())
            commit(EditIntent.createCreateResource(id = ResourceId(value = "late"), record = Note("Late").record)).shouldBeCommitted()

            wire
                .read(earlier)
                .shouldBeInstanceOf<ReadCollectionResponse.StaleObservationErrorWrapper>()
                .value.actual shouldBe AuthoringObservationId(value = views.read { it.observationId })
        }
    }

    test("a read against another catalog is refused with the current generation") {
        withCollectionReads(noteCatalog, notes.records()) { wire ->
            wire
                .read(readRequest().copy(generation = CatalogGeneration(value = "previous")))
                .shouldBeInstanceOf<ReadCollectionResponse.CatalogChangedErrorWrapper>()
                .value.actualGeneration shouldBe generation
        }
    }

    test("a request no caller may send is refused with the reason") {
        withCollectionReads(noteCatalog, notes.records()) { wire ->
            val nameless =
                CollectionReadSource.ResourcesWrapper(ResourceCollection.partial(contexts = listOf(ResourceId(value = ""))))
            val refused =
                mapOf(
                    readRequest(limit = 0) to "between 1 and 200",
                    readRequest(limit = 201) to "between 1 and 200",
                    readRequest().copy(range = CollectionReadRange(from = -1, limit = 10)) to "before the first",
                    readRequest(source = nameless) to "",
                    readRequest().copy(source = CollectionReadSource.UNKNOWN) to "unknown",
                    readRequest(removed = setOf(ResourceId(value = "never-saved"))) to "removes an unknown resource",
                )
            refused.forEach { (request, reason) ->
                withClue(request) {
                    val diagnostic =
                        wire
                            .read(request)
                            .shouldBeInstanceOf<ReadCollectionResponse.InvalidErrorWrapper>()
                            .value.diagnostics
                            .single()
                    diagnostic.code shouldBe "invalid_read"
                    diagnostic.message shouldContain reason
                }
            }
        }
    }
}
