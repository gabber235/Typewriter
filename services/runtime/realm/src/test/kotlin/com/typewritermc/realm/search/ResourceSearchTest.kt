package com.typewritermc.realm.search

import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.SearchRank
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaLibrary
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.definitions
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.member
import com.typewritermc.types.named
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.setValue
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeSameInstanceAs
import io.kotest.property.checkAll
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random

val ResourceSearchTest by testSuite {
    fun id(value: String) = ResourceId(value = value)

    fun AuthoringView.find(query: String) = searchResources(ResourceSearch(query, limit = 10)).hits.map { it.resource.value }

    fun AuthoringLease.editing(
        edits: Map<String, Note>,
        removed: Set<String> = emptySet(),
    ) = operationObservation(WorkingObservation(root.observationId, edits.records(), removed.mapTo(linkedSetOf(), ::id)))

    fun saving(
        name: String,
        note: Note,
    ) = EditIntent.createCreateResource(id = id(name), record = note.record)

    test("every search gives the resources, order and total a full scan of the saved notes and the unsaved edits gives") {
        val random = Random(97)
        val saved = (0 until 14).associate { "note-$it" to random.note() }
        RealmFixture.of(noteCatalog, saved.records()).use { realm ->
            realm.views.capture().use { lease ->
                checkAll(noteSearchConfig, noteSearches(saved)) { case ->
                    val expected = case.scan(saved)

                    val range = lease.editing(case.edited, case.removed).searchResources(case.search)

                    withClue(case) {
                        range.hits.map { it.resource.value } shouldBe expected.drop(case.from).take(case.limit)
                        range.total shouldBe expected.size
                    }
                }
            }
        }
    }

    test("a hit carries the record it was found in and how it matched") {
        val saved = mapOf("exact" to Note("Red  Keep"), "nested" to Note("Castle", "under the red keep"), "start" to Note("Red Keep Gate"))
        RealmFixture.of(noteCatalog, saved.records()).use { realm ->
            realm.views.capture().use { lease ->
                val hits = lease.root.searchResources(ResourceSearch(" red keep ", limit = 10)).hits

                hits.map { it.resource.value to it.rank } shouldBe
                    listOf("exact" to SearchRank.EXACT_NAME, "start" to SearchRank.NAME_START, "nested" to SearchRank.CONTENT)
                hits.map { it.record } shouldBe hits.map { lease.root.resources[it.resource] }
            }
        }
    }

    test("readers with different unsaved edits and a commit in between each find only their own state") {
        RealmFixture.of(noteCatalog, mapOf("a" to Note("Alpha"), "b" to Note("Beta")).records()).use { realm ->
            realm.views.capture().use { before ->
                val first = before.editing(mapOf("a" to Note("Dragon")))
                val second = before.editing(mapOf("c" to Note("Dragon")), removed = setOf("a"))
                realm.commit(saving("d", Note("Dragon"))).shouldBeCommitted()

                first.find("dragon") shouldBe listOf("a")
                second.find("dragon") shouldBe listOf("c")
                second.find("alpha") shouldBe emptyList()
                before.root.find("dragon") shouldBe emptyList()
                before.root.find("alpha") shouldBe listOf("a")
                realm.views.capture().use { it.root.find("dragon") shouldBe listOf("d") }
            }
        }
    }

    test("unsaved edits and commits prepare only the text they change and share the rest") {
        RealmFixture.of(noteCatalog, mapOf("kept" to Note("Kept"), "edited" to Note("Edited")).records()).use { realm ->
            val prepared =
                realm.views.capture().use { lease ->
                    // The edits are searched first, so they are what makes the saved text.
                    val working = lease.editing(mapOf("edited" to Note("Draft"))).searchTexts
                    val saved = lease.root.searchTexts

                    working.getValue(id("kept")) shouldBeSameInstanceAs saved.getValue(id("kept"))
                    working.getValue(id("edited")).name shouldBe "draft"
                    saved.getValue(id("edited")).name shouldBe "edited"
                    saved
                }
            realm.commit(saving("first", Note("First"))).shouldBeCommitted()
            realm.commit(delete(id("edited")), saving("second", Note("Second"))).shouldBeCommitted()

            realm.views.capture().use { lease ->
                lease.root.searchTexts.keys shouldBe setOf(id("kept"), id("first"), id("second"))
                lease.root.searchTexts.getValue(id("kept")) shouldBeSameInstanceAs prepared.getValue(id("kept"))
            }
        }
    }

    test("a resource whose type another resource declares is found by its name, also while an unsaved removal takes that type away") {
        val page =
            setup("search-declared-type") {
                formulaPage {
                    val reward = customType("Reward") { field("gold", intUse) }
                    formula("first_reward", fieldKey(reward), "Reward(gold = 1)")
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            views.capture().use { lease ->
                fun AuthoringView.rank() =
                    searchResources(ResourceSearch("first_reward", limit = 10)).hits.single { it.resource == demo.firstReward }.rank

                lease.root.rank() shouldBe SearchRank.EXACT_NAME
                lease
                    .operationObservation(WorkingObservation(lease.root.observationId, removals = setOf(demo.reward)))
                    .rank() shouldBe SearchRank.EXACT_NAME
                lease.root.rank() shouldBe SearchRank.EXACT_NAME
            }
        }
    }

    test("a search inside a context finds only what the context owns at any depth") {
        val library =
            setup("search-contexts") {
                formulaLibrary {
                    book("near") { page("near-page") { smith("Smith", key = "near-smith") } }
                    book("far") { page("far-page") { smith("Smith", key = "far-smith") } }
                }
            }
        withSetup(library, catalog = routeFixtureCatalog) { handles ->
            views.capture().use { lease ->
                fun inside(vararg contexts: ResourceId) =
                    lease.root.searchResources(ResourceSearch("smith", contexts = contexts.toSet(), limit = 1)).let { range ->
                        range.hits.map { it.resource } to range.total
                    }

                inside(handles.named("near")) shouldBe (listOf(handles.named("near-smith")) to 1)
                inside(handles.named("far-page")) shouldBe (listOf(handles.named("far-smith")) to 1)
                inside().second shouldBe 2
                val page = lease.root.searchResources(ResourceSearch(contexts = setOf(handles.named("far-page")), limit = 10))
                page.hits.map { it.resource } shouldContainExactlyInAnyOrder
                    listOf(handles.named("far-page"), handles.named("far-smith"))
            }
        }
    }

    test("a search for a supertype finds the one resource of a subtype behind many of other types") {
        val parent = definition("parent")
        val compatible = definition("compatible")
        val incompatible = definition("incompatible")
        val catalog =
            DefinitionCatalog(
                definitions {
                    record(parent, form = RecordForm.OPEN)
                    record(compatible, parents = listOf(parent.namedTemplate()))
                    record(incompatible)
                },
            )

        fun of(type: TypeDefinitionId) = AuthoringRecord.of(TypeSelection.of(type.namedUse()), emptyMap())
        val ahead = (0 until 256).associate { id("a_${it.toString().padStart(3, '0')}") to of(incompatible) }
        RealmFixture.of(catalog, ahead + (id("z_compatible") to of(compatible))).use { realm ->
            realm.views.capture().use { lease ->
                val range = lease.root.searchResources(ResourceSearch(roots = setOf(parent), limit = 100))

                range.hits.map { it.resource } shouldBe listOf(id("z_compatible"))
                range.total shouldBe 1
            }
        }
    }

    test("a search finds text, map keys and enum cases at any depth, and no field name, item ID or other value") {
        val holder = definition("holder")

        fun text(value: String) = DataValue.StringValueWrapper(value)

        fun item(value: String) = listOf(ListItem(id = ItemId(value = "item-id"), value = text(value)))
        val record =
            AuthoringRecord.of(
                TypeSelection.of(holder.namedUse()),
                mapOf(
                    "nested" to DataValue.named(definition("part").namedUse(), DataValue.record("deep" to text("inner"))),
                    "list" to DataValue.listValue(item("written")),
                    "set" to DataValue.setValue(item("member")),
                    "map" to DataValue.mapValue(listOf(MapRow(id = ItemId(value = "item-id"), key = text("key"), value = text("mapped")))),
                    "mood" to DataValue.named(definition("mood").member("cheerful").namedUse(), DataValue.UNIT),
                    "done" to DataValue.BooleanWrapper(true),
                ),
            )
        RealmFixture.of(DefinitionCatalog(definitions { record(holder) }), mapOf(id("holder") to record)).use { realm ->
            realm.views.capture().use { lease ->
                val authored = listOf("holder", "inner", "written", "member", "key", "mapped", "cheerful", "inner cheerful")
                authored.associateWith { lease.root.find(it) } shouldBe authored.associateWith { listOf("holder") }
                val other = listOf("nested", "deep", "part", "item-id", "mood", "true")
                other.associateWith { lease.root.find(it) } shouldBe other.associateWith { emptyList() }
            }
        }
    }

    test("a search for an applied generic type finds a resource only when its chosen argument matches") {
        val box = definition("box")
        val first = definition("first")
        val second = definition("second")
        val catalog =
            DefinitionCatalog(
                definitions {
                    record(box, parameters = listOf(TypeParameter.partial(key = ParameterKey(owner = box, index = 0), name = "T")))
                    record(first)
                    record(second)
                },
            )
        val boxed = AuthoringRecord.of(TypeSelection.of(box, mapOf(0 to first.use())), emptyMap())
        RealmFixture.of(catalog, mapOf(id("boxed") to boxed)).use { realm ->
            realm.views.capture().use { lease ->
                fun of(argument: TypeDefinitionId) =
                    lease.root
                        .searchResources(ResourceSearch(target = box.namedUse(listOf(argument.use())), limit = 10))
                        .hits
                        .map { it.resource }

                of(first) shouldBe listOf(id("boxed"))
                of(second) shouldBe emptyList()
            }
        }
    }

    test("the realm root is never found while its sections are") {
        RealmFixture.core().use { realm ->
            val root = realm.singleOf(RealmRootDefinition.id)
            realm.views.capture().use { lease ->
                val everything = lease.root.searchResources(ResourceSearch(limit = 10))

                everything.hits.map { it.resource } shouldContainExactlyInAnyOrder realm.resources.keys - root
                everything.total shouldBe realm.resources.size - 1
                lease.root.find(root.value) shouldBe emptyList()
            }
        }
    }
}
