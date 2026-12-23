@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.authoring

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.edit.expectations
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.realm.checking.nameFinding
import com.typewritermc.realm.checking.recount
import com.typewritermc.realm.checking.rename
import com.typewritermc.realm.checking.rerunCatalog
import com.typewritermc.realm.edit.MemoryAuthoringStorage
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.openCatalogLeases
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.unobserved
import com.typewritermc.realm.testing.unobservedPin
import com.typewritermc.testkit.definitions
import com.typewritermc.types.actualType
import com.typewritermc.types.integer
import com.typewritermc.types.items
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.payload
import com.typewritermc.types.template
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.longs.shouldBeGreaterThan
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.math.BigInteger
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

val AuthoringViewStoreTest by testSuite {
    test("operation overlays require the exact saved observation and preserve saved state") {
        val id = ResourceId(value = "operation-page")
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), mapOf(id to record(name = "Saved"))).use { realm ->
            val token =
                realm.views.capture().use { saved ->
                    val working =
                        saved.operationObservation(
                            WorkingObservation(saved.root.observationId, mapOf(id to record(name = "Draft"))),
                        )
                    (
                        working.resources
                            .getValue(id)
                            .fieldMap
                            .getValue("name") as DataValue.StringValueWrapper
                    ).value shouldBe "Draft"
                    (
                        saved.root.resources
                            .getValue(id)
                            .fieldMap
                            .getValue("name") as DataValue.StringValueWrapper
                    ).value shouldBe "Saved"
                    saved.root.observationId
                }
            realm.commit(rename(id, "Other panel")).shouldBeCommitted()
            realm.views.capture().use { next ->
                (next.root.observationId != token) shouldBe true
                shouldThrow<com.typewritermc.realm.operation.StaleOperationObservation> {
                    next.operationObservation(WorkingObservation(token, mapOf(id to record(name = "Draft"))))
                }
            }
        }
    }
    test("a direct field read follows the declared default until the creator writes the field") {
        data class NameOf(
            val id: ResourceId,
        ) : RealmQuery<String?> {
            context(reads: RealmReads)
            override fun compute(): String? = tracked().read(boundPath<String>(location(id, "name"), TEXT_USE)).available()
        }

        val id = ResourceId(value = "page")
        val types =
            definitions {
                record(TEST_TYPE) {
                    field("name", skirout.editor.v1.type_catalog.ScalarKind.TEXT.template, DataValue.StringValueWrapper("Default"))
                }
            }
        val empty = AuthoringRecord.of(configuration = record().configuration, fields = emptyMap())
        RealmFixture.of(DefinitionCatalog(types), mapOf(id to empty)).use { realm ->
            realm.views.capture().use { view ->
                realm.views.unobservedPin { it.reads.read(NameOf(id)) } shouldBe "Default"
                view.root.resources
                    .getValue(id)
                    .fieldMap
                    .isEmpty() shouldBe true
            }
            realm.commit(rename(id, "Story")).shouldBeCommitted()
            realm.views.unobservedPin { it.reads.read(NameOf(id)) } shouldBe "Story"
        }
    }

    test("a view keeps one graph for its whole life, which answers it whatever commits since") {
        /** The name stored on [id], read through the graph. */
        data class NameOf(
            val id: ResourceId,
        ) : RealmQuery<String?> {
            context(reads: RealmReads)
            override fun compute(): String? = tracked().read(boundPath<String>(location(id, "name"), TEXT_USE)).available()
        }
        val id = ResourceId(value = "page")
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), mapOf(id to record(name = "Quest"))).use { realm ->
            realm.views.capture().use { earlier ->
                realm.commit(rename(id, "Story")).shouldBeCommitted()
                val first = realm.views.forkAt(earlier.root)
                unobserved { first.pin(it).read(NameOf(id)) } shouldBe "Quest"

                realm.commit(rename(id, "Saga")).shouldBeCommitted()

                unobserved { first.pin(it).read(NameOf(id)) } shouldBe "Quest"
                (realm.views.forkAt(earlier.root) === first) shouldBe true
            }
        }
    }
    test("a view whose fork a reset of the live graph ended gets a graph of its own that still answers it") {
        /** The name stored on [id], read through the graph. */
        data class NameOf(
            val id: ResourceId,
        ) : RealmQuery<String?> {
            context(reads: RealmReads)
            override fun compute(): String? = tracked().read(boundPath<String>(location(id, "name"), TEXT_USE)).available()
        }
        val id = ResourceId(value = "page")
        val catalog = DefinitionCatalog(TEST_DEFINITIONS)
        RealmFixture.of(catalog, mapOf(id to record(name = "Quest"))).use { realm ->
            realm.commit(rename(id, "Story")).shouldBeCommitted()
            realm.views.capture().use { renamed ->
                // A fork of the live graph, made while the view is current.
                realm.views.forkAt(renamed.root)
                realm.views.install(realm.views.prepare(AuthoringViewDelta(catalog = catalog.lease(CatalogGeneration(value = "next")))))

                val own = realm.views.forkAt(renamed.root)
                own.stale shouldBe false
                unobserved { own.pin(it).read(NameOf(id)) } shouldBe "Story"
            }
        }
    }
    test("an edit of one field reruns no reader of another field of the same resource") {
        /** The name stored on [id], read through the graph. */
        data class StoredName(
            val id: ResourceId,
        ) : RealmQuery<String?> {
            context(reads: RealmReads)
            override fun compute(): String? = tracked().read(boundPath<String>(location(id, "name"), TEXT_USE)).available()
        }
        val id = ResourceId(value = "page")
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), mapOf(id to record(name = "Quest"))).use { realm ->
            realm.views.unobservedPin { it.reads.read(StoredName(id)) } shouldBe "Quest"
            realm.commit(recount(id, 5)).shouldBeCommitted()

            lateinit var counts: GraphWork.Counts
            GraphWork.counted({ counts = it.counts() }) { work -> realm.views.pin(work).use { it.reads.read(StoredName(id)) } } shouldBe
                "Quest"
            counts shouldBe GraphWork.Counts(read = 1)
        }
    }
    test("retained views preserve original values while new reads see installed state") {
        val id = ResourceId(value = "page")
        val original = record(name = "Quest", numbers = listOf("a" to 1, "b" to 2))
        val realm = RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), mapOf(id to original))
        val openLeases = realm.openCatalogLeases()
        realm.use {
            val retained = realm.views.capture()
            realm
                .commit(
                    rename(id, "Story"),
                    EditIntent.createMove(at = location(id, "numbers"), item = ItemId(value = "a"), after = ItemId(value = "b")),
                ).shouldBeCommitted()
            retained.root.resources[id] shouldBe original
            realm.views.capture().use {
                CapturedAuthoringReads(it.root).read(boundPath<String>(location(id, "name"), TEXT_USE)).available()
            } shouldBe "Story"
            CapturedAuthoringReads(retained.root).members(boundCollectionPath(location(id, "numbers"))) shouldBe
                listOf(ItemId(value = "a"), ItemId(value = "b"))
            retained.close()
        }
        openLeases() shouldBe 0
    }
    test("a read context resumes its original view while retained and is refused once released") {
        val id = ResourceId(value = "page")
        val original = record(name = "Quest")
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), mapOf(id to original)).use { realm ->
            val lease = realm.views.capture()
            val context = lease.root.readContext
            realm.commit(rename(id, "Story")).shouldBeCommitted()

            realm.views.retain(context).use { it.root.resources[id] } shouldBe original
            lease.close()

            shouldThrow<IllegalArgumentException> { realm.views.retain(context) }.message shouldBe
                "The original read view is no longer retained."
        }
    }
    test("a failed reload serves no stale current state, keeps retained reads and succeeds on the next capture") {
        val id = ResourceId(value = "page")
        val original = record(name = "Quest")
        val storage = MemoryAuthoringStorage(AuthoringSeed(mapOf(id to original)))
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), storage = storage).use { realm ->
            realm.views.capture().use { retained ->
                // The commit saves but loses its result, so the Realm reloads saved authoring on the next read.
                storage.failAfterWrite = true
                shouldThrow<IllegalStateException> { realm.commit(rename(id, "Story")) }
                storage.failAfterWrite = false
                storage.failReads = true

                shouldThrow<IllegalStateException> { realm.views.capture() }.message shouldBe "read unavailable"
                retained.root.resources[id] shouldBe original
                storage.failReads = false
                realm.views.capture().use { it.root.resources[id] } shouldBe record(name = "Story")
            }
        }
    }
    test("staged reads keep expectations from the original baseline") {
        val id = ResourceId(value = "page")
        val original = record(name = "Quest")
        captured(mapOf(id to original)) { lease ->
            val staged = lease.root.next(mapOf(id to record(name = "Story")))
            val reads = CapturedAuthoringReads(lease.root, reading = { staged })
            reads.read(boundPath<String>(location(id, "name"), TEXT_USE)).available() shouldBe "Story"
            val expected =
                reads.observations().filterIsInstance<skirout.editor.v1.authoring_facts.EditExpectation.ValueWrapper>().single {
                    it.value.at ==
                        location(id, "name")
                }
            expected.value.expected shouldBe DataValue.StringValueWrapper("Quest")
        }
    }
    test("a captured view keeps the seed it was given when the caller changes it afterwards") {
        val id = ResourceId(value = "page")
        val arguments = mutableListOf<TypeUse>(INT_USE)
        val items = mutableListOf(ListItem(id = ItemId(value = "root"), value = DataValue.integer(BigInteger.ONE)))
        val fields =
            mutableMapOf<String, DataValue>(
                "name" to DataValue.StringValueWrapper("Quest"),
                "count" to DataValue.integer(BigInteger.ONE),
                "numbers" to DataValue.named(LIST_TYPE.namedUse(arguments), DataValue.listValue(items)),
            )
        val seed = mutableMapOf(id to AuthoringRecord.of(TypeSelection.of(TEST_TYPE.namedUse()), fields))
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), seed).use { realm ->
            seed.clear()
            fields["name"] = DataValue.StringValueWrapper("Changed")
            arguments += TEXT_USE
            items += ListItem(id = ItemId(value = "late"), value = DataValue.integer(BigInteger.TWO))

            realm.views.capture().use { lease ->
                val captured = lease.root.resources.getValue(id)
                captured.fieldMap.getValue("name") shouldBe DataValue.StringValueWrapper("Quest")
                val numbers = captured.fieldMap.getValue("numbers") as DataValue.NamedWrapper
                numbers.actualType.arguments shouldBe listOf(INT_USE)
                (numbers.payload as DataValue.ListValueWrapper).items.map(ListItem::id) shouldBe listOf(ItemId(value = "root"))
            }
        }
    }
    test("a staged view keeps the upserts it was given when the caller changes them afterwards") {
        val id = ResourceId(value = "page")
        captured(mapOf(id to record(name = "Quest"))) { lease ->
            val items = mutableListOf(ListItem(id = ItemId(value = "staged"), value = DataValue.integer(BigInteger.TWO)))
            val fields =
                mutableMapOf<String, DataValue>(
                    "name" to DataValue.StringValueWrapper("Story"),
                    "count" to DataValue.integer(BigInteger.TWO),
                    "numbers" to DataValue.named(LIST_USE, DataValue.listValue(items)),
                )
            val upserts = mutableMapOf(id to AuthoringRecord.of(TypeSelection.of(TEST_TYPE.namedUse()), fields))
            val staged = lease.root.next(upserts)

            upserts.clear()
            fields["name"] = DataValue.StringValueWrapper("Changed")
            items.clear()

            val kept = staged.resources.getValue(id)
            kept.fieldMap.getValue("name") shouldBe DataValue.StringValueWrapper("Story")
            val numbers = kept.fieldMap.getValue("numbers") as DataValue.NamedWrapper
            (numbers.payload as DataValue.ListValueWrapper).items.map(ListItem::id) shouldBe listOf(ItemId(value = "staged"))
        }
    }
    test("a capture evaluation of a view retained across installs computes on the view's own graph once") {
        val first = ResourceId(value = "first")
        RealmFixture.of(rerunCatalog(), mapOf(first to record(name = "bad"))).use { realm ->
            realm.checks
            realm.settle()
            realm.views.capture().use { retained ->
                realm.commitChecked(rename(first, "valid"))
                // Judging a release of the retained view answers a name on a fork of the live graph as it is now.
                unobserved { work ->
                    nameFinding(retained.root.catalog.generation, ValueLocation.of(first)).judgedForRelease(retained.root, work)
                }
                val computed = {
                    realm.telemetry
                        .counts(
                            "typewriter.realm.graph_work",
                            listOf("realm.operation", "graph.work"),
                        )[listOf("capture.evaluation", "computed")]
                        ?: 0L
                }
                realm.commitChecked(rename(first, "bad"))
                realm.checks.evaluateCapture(retained.root)
                val once = computed()

                // The view's one graph keeps what it computed, so a later evaluation computes nothing however many commits since.
                realm.commitChecked(rename(first, "valid"))
                realm.checks.evaluateCapture(retained.root)

                computed() shouldBe once
            }
        }
    }
    test("a view of another catalog generation keeps its graph across live commits") {
        val first = ResourceId(value = "first")
        RealmFixture.of(rerunCatalog(), mapOf(first to record(name = "bad"))).use { realm ->
            realm.checks
            realm.settle()
            val lease = rerunCatalog().lease(CatalogGeneration(value = "other"))
            val other = realm.views.prepare(AuthoringViewDelta(catalog = lease))
            try {
                // Judging a release of the other view answers a name on the graph that view has, never the live one.
                val judge = {
                    realm.views.counting(GraphOperation.RELEASE_JUDGEMENT) { work ->
                        nameFinding(other.catalog.generation, ValueLocation.of(first)).judgedForRelease(other, work)
                    }
                }
                val computed = {
                    realm.telemetry.counts(
                        "typewriter.realm.graph_work",
                        listOf("realm.operation", "graph.work"),
                    )[listOf("release.judgement", "computed")]
                }
                judge()
                val firstJudgement = computed().shouldNotBeNull()
                firstJudgement shouldBeGreaterThan 0

                realm.commitChecked(rename(first, "valid"))
                judge()

                computed() shouldBe firstJudgement
            } finally {
                other.catalog.close()
                lease.close()
            }
        }
    }

    test("an install waits until a current read in progress has finished") {
        val id = ResourceId(value = "page")
        RealmFixture.of(DefinitionCatalog(TEST_DEFINITIONS), mapOf(id to record(name = "Quest"))).use { realm ->
            val store = realm.views
            val executor = Executors.newFixedThreadPool(2)
            val reading = CountDownLatch(1)
            val installing = CountDownLatch(1)
            val installation =
                FutureTask {
                    installing.countDown()
                    runBlocking { realm.commit(rename(id, "Story")) }
                }
            try {
                val read =
                    executor.submit<Pair<Boolean, AuthoringRecord?>> {
                        store.read {
                            reading.countDown()
                            installing.await(2, TimeUnit.SECONDS)
                            // While this read runs, the commit another thread started cannot install, so the current
                            // state read again on this thread is still the one the read began with.
                            val installed =
                                runCatching { installation.get(200, TimeUnit.MILLISECONDS) }.exceptionOrNull() !is TimeoutException
                            installed to store.read { current -> current.resources[id] }
                        }
                    }
                reading.await(2, TimeUnit.SECONDS) shouldBe true
                executor.execute(installation)

                read.get(5, TimeUnit.SECONDS) shouldBe (false to record(name = "Quest"))
                installation.get(2, TimeUnit.SECONDS).shouldBeCommitted()
                store.capture().use { it.root.resources[id] } shouldBe record(name = "Story")
            } finally {
                executor.shutdownNow()
            }
        }
    }
}
