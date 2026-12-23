package com.typewritermc.realm.collection

import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.PENDING_GENERIC
import com.typewritermc.realm.authoring.PENDING_GENERIC_DEFINITION
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.namedBy
import com.typewritermc.types.integer
import com.typewritermc.types.named
import com.typewritermc.types.payload
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.property.checkAll
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random

val CollectionReadTest by testSuite {
    val catalog = DefinitionCatalog(TEST_DEFINITIONS + PENDING_GENERIC_DEFINITION)
    val stranger = ResourceId(value = "stranger") to AuthoringRecord.of(TypeSelection.of(PENDING_GENERIC, emptyMap()), emptyMap())

    test("every view shows the rows a full scan of the saved things and the unsaved edits finds, in the same order") {
        val random = Random(41)
        val saved = (0 until 12).associate { "thing-$it" to random.thing() }
        RealmFixture.of(catalog, saved.records() + stranger).use { realm ->
            realm.views.capture().use { lease ->
                checkAll(collectionCaseConfig, collectionCases(saved)) { case ->
                    val removals = case.removed.mapTo(linkedSetOf()) { ResourceId(value = it) }
                    val working = lease.operationObservation(WorkingObservation(lease.root.observationId, case.edited.records(), removals))
                    val expected = case.scan(saved)

                    val range = working.readCollection(things(), case.view)

                    withClue(case) {
                        range.rows.map { it.resource.value } shouldBe expected.drop(case.from).take(case.limit)
                        range.total shouldBe expected.size
                    }
                }
            }
        }
    }

    test("a searched view restricts, ranks and counts every row before it takes the range, and an order it asks for wins") {
        val saved =
            mapOf(
                "a-word" to Thing("Red Dragon", 1),
                "b-none" to Thing("Goblin", 1),
                "c-start" to Thing("Dragon Slayer", 2),
                "d-empty" to Thing("Dragon", 0),
                "e-exact" to Thing("dragon", 3),
            )
        RealmFixture.of(catalog.copy(displays = namedBy("name")), saved.records()).use { realm ->
            realm.views.capture().use { lease ->
                fun read(vararg order: CollectionOrder) =
                    lease.root
                        .readCollection(
                            things(),
                            CollectionView(
                                where = isAfter(rowField("count"), DataValue.integer(0)),
                                search = "dragon",
                                order = order.toList(),
                                limit = 2,
                            ),
                        ).let { range -> range.rows.map { it.resource.value } to range.total }

                read() shouldBe (listOf("e-exact", "c-start") to 3)
                read(CollectionOrder(rowField("count"))) shouldBe (listOf("a-word", "c-start") to 3)
            }
        }
    }

    test("a row carries its key, its declared fields and whether it can be chosen") {
        val saved = mapOf("empty" to Thing("Empty", 0), "full" to Thing("Full", 3))
        RealmFixture.of(catalog, saved.records()).use { realm ->
            val range = realm.views.read { it.readCollection(things(), CollectionView(limit = 10)) }

            range.rows.map { ((it.key as DataValue.NamedWrapper).payload as DataValue.StringValueWrapper).value } shouldBe
                listOf("empty", "full")
            range.rows.map { it.selectable } shouldBe listOf(false, true)
        }
    }

    test("a collection whose rows share a key is refused instead of losing one of them") {
        val saved = mapOf("first" to Thing("Same", 1), "second" to Thing("Same", 2))
        RealmFixture.of(catalog, saved.records()).use { realm ->
            shouldThrow<InvalidCollection> {
                realm.views.read { it.readCollection(things(key = rowField("name")), CollectionView(limit = 1)) }
            }.message shouldBe "Two rows of the collection things have the same key."
        }
    }
}
