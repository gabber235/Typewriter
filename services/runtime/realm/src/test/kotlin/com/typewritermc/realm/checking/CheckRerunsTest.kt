package com.typewritermc.realm.checking

import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.library.BookDefinition
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.realm.authoring.GRAPH_CATALOG
import com.typewritermc.realm.authoring.GRAPH_NODES
import com.typewritermc.realm.authoring.Reach
import com.typewritermc.realm.authoring.apply
import com.typewritermc.realm.authoring.evidenceNow
import com.typewritermc.realm.authoring.freshNow
import com.typewritermc.realm.authoring.graphEdits
import com.typewritermc.realm.authoring.graphRecord
import com.typewritermc.realm.authoring.judgedAt
import com.typewritermc.realm.authoring.liveAndFreshUnderOnePin
import com.typewritermc.realm.authoring.liveNow
import com.typewritermc.realm.authoring.location
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.authoring.record
import com.typewritermc.realm.authoring.relink
import com.typewritermc.realm.edit.MemoryAuthoringStorage
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.routes.resource
import com.typewritermc.realm.testing.NOT_ONE
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.TestCheckProviders
import com.typewritermc.realm.testing.UsagesOf
import com.typewritermc.realm.testing.checksOf
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.commitDefinition
import com.typewritermc.realm.testing.commitRecordUser
import com.typewritermc.realm.testing.commitTypeDefinition
import com.typewritermc.realm.testing.computedVar
import com.typewritermc.realm.testing.contentLink
import com.typewritermc.realm.testing.createEntry
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.graphLinkRuns
import com.typewritermc.realm.testing.graphLinksOf
import com.typewritermc.realm.testing.graphWorkOf
import com.typewritermc.realm.testing.grewFrom
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.marked
import com.typewritermc.realm.testing.notOneRule
import com.typewritermc.realm.testing.openCatalogLeases
import com.typewritermc.realm.testing.plain
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.plainVar
import com.typewritermc.realm.testing.rerunSince
import com.typewritermc.realm.testing.resources
import com.typewritermc.realm.testing.setDefinitionValue
import com.typewritermc.realm.testing.setTypes
import com.typewritermc.realm.testing.setVar
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.settledRuns
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.staticPage
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.typeUse
import com.typewritermc.realm.testing.unobservedPin
import com.typewritermc.realm.testing.usagesOf
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.cases
import com.typewritermc.testkit.search
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.inspectors.forAll
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import io.kotest.property.Arb
import io.kotest.property.arbitrary.list
import io.kotest.property.checkAll
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.checking.CheckOutcome
import skirout.editor.v1.checking.FindingStatus
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId
import java.lang.ref.WeakReference
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import kotlin.time.Duration.Companion.seconds

val CheckRerunsTest by testSuite {
    val first = ResourceId(value = "first")
    val second = ResourceId(value = "second")
    val third = ResourceId(value = "third")
    val seed = mapOf(first to record(name = "bad"))

    test("start runs every check once") {
        reruns(seed) {
            runsByLabel() shouldBe mapOf("name@first" to 1L, "count@first" to 1L, "ghost" to 1L, "selection" to 1L, "content" to 1L)
        }
    }

    test("a commit reruns the check that read the changed field") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            commitChecked(rename(first, "valid"))

            rerunLabelsSince(before) shouldContain "name@first"
            reportedByLabel().map { it.first } shouldNotContain "name@first"
        }
    }

    test("a commit reruns no check that read other fields of that resource") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            commitChecked(rename(first, "valid"))

            rerunLabelsSince(before) shouldBe setOf("name@first")
        }
    }

    test("a commit that changes nothing anyone read reruns nothing") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            commitChecked(renumber(first))

            rerunLabelsSince(before) shouldBe emptySet()
        }
    }

    test("a rerun with an equal result gives an equal set and sends no hint") {
        reruns(seed) {
            views.capture().use { earlier ->
                val sent = hints
                commitChecked(renumber(first))

                capturedByLabel(earlier.root) shouldBe liveByLabel()
                hints shouldBe sent
            }
        }
    }

    test("creating an unrelated resource keeps a finding current, and its evidence holds no resource ids fact") {
        reruns(seed) {
            val before = findingsOf("name@first")
            commitChecked(create(second))

            findingsOf("name@first") shouldBe before
            findingsOf("name@first").status shouldBe FindingStatus.CURRENT
            findingsOf("name@first").evidence.holdsResourceIds shouldBe false
        }
    }

    test("a check that selected resources has the resource ids fact in its evidence") {
        reruns(seed) {
            findingsOf("selection").evidence.holdsResourceIds shouldBe true
        }
    }

    test("a check that read a missing resource reruns when it appears") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            commitChecked(create(GHOST))

            rerunLabelsSince(before) shouldContain "ghost"
            reportedByLabel() shouldNotContain ("ghost" to "Ghost is missing.")
        }
    }

    test("a check that read a selection reruns when a resource joins it") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            commitChecked(create(second))

            rerunLabelsSince(before) shouldContain "selection"
            reportedByLabel() shouldNotContain ("selection" to "Fewer than two resources.")
        }
    }

    test("creating a resource reruns no check of another resource") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            commitChecked(create(second))

            rerunLabelsSince(before) shouldBe setOf("count@second", "name@second", "selection")
        }
    }

    test("a value edit, a created and a removed resource cost no more graph work in a realm with twice the resources") {
        suspend fun costs(resources: Int): List<Long> {
            val others = (0 until resources).associate { ResourceId(value = "other_$it") to record(name = "valid") }
            lateinit var costs: List<Long>
            reruns(seed + others, rerunCatalog(checksOf(30, ResourceChecks))) {
                // The first commit warms what commits read on the live graph; the gate is on the ones after it.
                commitChecked(recount(first, 1))
                costs =
                    listOf(
                        graphWorkOf { commitChecked(rename(first, "valid")) },
                        graphWorkOf { commitChecked(create(second)) },
                        graphWorkOf { commitChecked(EditIntent.createDeleteResource(id = second)) },
                    )
            }
            return costs
        }

        val small = costs(20)
        costs(40).zip(small).forAll { (large, small) -> large shouldBeLessThanOrEqual small }
    }

    test("a resource created by a commit gets its checks scheduled, and a removed one loses them") {
        reruns(seed) {
            commitChecked(create(second, name = "bad"))
            settle()
            reportedByLabel() shouldContain ("name@second" to "Name is invalid.")

            commitChecked(EditIntent.createDeleteResource(id = second))
            settle()
            checks.findings().map { it.ticket.instance.label }.filter { it.endsWith("@second") } shouldBe emptyList()
        }
    }

    test("removing and restoring a resource gives it findings again") {
        reruns(seed) {
            commitChecked(EditIntent.createDeleteResource(id = first))
            commitChecked(EditIntent.createCreateResource(id = first, record = record(name = "bad")))
            settle()

            reportedByLabel() shouldContain ("name@first" to "Name is invalid.")
            findingsOf("name@first").status shouldBe FindingStatus.CURRENT
        }
    }

    test("a check's evidence lists every fact it read, also through a memo") {
        reruns(seed) {
            val before = findingsOf("name@first").evidence
            commitChecked(renumber(first))

            findingsOf("name@first").evidence shouldBe before
            before.valueLocations() shouldContain location(first, "name")
        }
    }

    test("findings stay current while nothing they read changed") {
        reruns(seed) {
            val before = checks.findings()
            commitChecked(renumber(first))
            commitChecked(recount(first, 1))
            settle()

            checks.findings() shouldBe before
            checks.findings().map { it.status }.toSet() shouldBe setOf(FindingStatus.CURRENT)
        }
    }

    test("two quick commits settle on the findings of the last one") {
        reruns(seed) {
            commit(rename(first, "other")).shouldBeCommitted()
            commit(rename(first, "valid")).shouldBeCommitted()
            settle()

            reportedByLabel().map { it.first } shouldNotContain "name@first"
            checks.findings().map { it.status }.toSet() shouldBe setOf(FindingStatus.CURRENT)
        }
    }

    test("a check that throws keeps its failure finding, and later commits still rerun checks") {
        reruns(mapOf(first to record(name = "throw"))) {
            findingsOf("name@first").failureCodes shouldBe listOf("check_callback_failed")

            commitChecked(recount(first, -1))
            settle()
            findingsOf("name@first").failureCodes shouldBe listOf("check_callback_failed")
            reportedByLabel() shouldContain ("count@first" to "Count is negative.")

            commitChecked(rename(first, "valid"))
            settle()
            findingsOf("name@first").failureCodes shouldBe emptyList()
        }
    }

    test("a check whose own code recurses forever gets its failure finding, and the other checks stay current") {
        reruns(mapOf(first to record(name = "recurse"))) {
            findingsOf("name@first").failureCodes shouldBe listOf("check_callback_failed")
            findingsOf("count@first").status shouldBe FindingStatus.CURRENT
            findingsOf("count@first").failureCodes shouldBe emptyList()
        }
    }

    test("a check that throws NoClassDefFoundError gets its failure finding, and later passes still run") {
        reruns(mapOf(first to record(name = "linkage"))) {
            findingsOf("name@first").failureCodes shouldBe listOf("check_callback_failed")

            commitChecked(rename(first, "valid"))
            settle()
            findingsOf("name@first").failureCodes shouldBe emptyList()
        }
    }

    test("a check provider whose register throws NoClassDefFoundError gives one registration finding") {
        reruns(seed, rerunCatalog(checksOf(31, UnlinkableChecks))) {
            checks.findings().flatMap { it.failureCodes } shouldBe listOf("check_registration_failed")
        }
    }

    test("a new generation reruns every check") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            owner.activateCatalog(rerunCatalog().lease(CatalogGeneration(value = "next")), {}, {})

            rerunLabelsSince(before) shouldBe setOf("content", "count@first", "ghost", "name@first", "selection")
        }
    }

    test("a changed finding sends a hint") {
        reruns(seed) {
            val sent = hints
            commitChecked(rename(first, "valid"))
            settle()

            hints shouldBe sent + 1
        }
    }

    test("a removed instance sends a hint") {
        reruns(seed + (second to record(name = "valid"))) {
            val sent = hints
            commitChecked(EditIntent.createDeleteResource(id = second))
            settle()

            (hints > sent) shouldBe true
        }
    }

    test("a pass of memo hits sends no hint") {
        reruns(seed) {
            val sent = hints
            commitChecked(renumber(first))
            settle()

            hints shouldBe sent
        }
    }

    test("a view replaced by later commits becomes collectable") {
        reruns(seed) {
            val old = WeakReference(currentView)
            repeat(3) { commitChecked(recount(first, it + 2)) }
            settle()

            eventually(10.seconds) {
                System.gc()
                old.get() shouldBe null
            }
        }
    }

    test("publication judges the captured view even when a commit landed after the capture") {
        reruns(mapOf(first to record(name = "valid"))) {
            views.capture().use { capture ->
                commitChecked(rename(first, "bad"))

                capturedByLabel(capture.root).getValue("name@first").first shouldBe emptyList()
                reportedByLabel() shouldContain ("name@first" to "Name is invalid.")
            }
        }
    }

    test("a failed persist reruns nothing, and the view and the graph stay as they were") {
        val storage = MemoryAuthoringStorage(AuthoringSeed(seed))
        reruns(seed, storage = storage) {
            val saved = resources
            val findings = checks.findings()
            val before = graphRuns.checkRuns()
            storage.failBeforeWrite = true
            runCatching { commit(rename(first, "valid")) }.isSuccess shouldBe false
            storage.failBeforeWrite = false

            rerunLabelsSince(before) shouldBe emptySet()
            resources shouldBe saved
            checks.findings() shouldBe findings
        }
    }

    test("a reload from storage with equal content reruns nothing") {
        reruns(seed) {
            val before = graphRuns.checkRuns()
            reloadFromStorage()

            rerunLabelsSince(before) shouldBe emptySet()
        }
    }

    test("a reload from storage that fails once leaves later commits rerunning checks") {
        val storage = MemoryAuthoringStorage(AuthoringSeed(seed))
        reruns(seed, storage = storage) {
            storage.failReads = true
            reloadFromStorage()
            settle()
            storage.failReads = false

            commitChecked(rename(first, "valid"))
            reportedByLabel().map { it.first } shouldNotContain "name@first"
            checks.findings().map { it.status }.toSet() shouldBe setOf(FindingStatus.CURRENT)
        }
    }

    test("a new generation installed during a pass ends on the new catalog's findings, with no pass mixing the two") {
        reruns(mapOf(first to record(name = "valid"))) {
            commit(rename(first, "gated")).shouldBeCommitted()
            RerunGate.awaitEntered()
            owner.activateCatalog(rerunCatalog().lease(CatalogGeneration(value = "next")), {}, {})
            RerunGate.release()
            settle()

            findingGenerations() shouldBe setOf("next")
            reportedByLabel() shouldContain ("name@first" to "Name is invalid.")
        }
    }

    test("publication reuses check results for what did not change") {
        reruns(seed + (second to record(name = "bad"))) {
            views.capture().use { earlier ->
                commitChecked(rename(first, "valid"))
                val runs = NameCheckRuns.snapshot()

                capturedByLabel(earlier.root).keys shouldContain "name@second"
                NameCheckRuns.since(runs) shouldBe mapOf(first to 1)
            }
        }
    }

    test("publication while a new generation installs does not mix catalogs") {
        reruns(seed) {
            val generation = generation
            views.capture().use { earlier ->
                owner.activateCatalog(rerunCatalog().lease(CatalogGeneration(value = "next")), {}, {})

                checks.evaluateCapture(earlier.root).results.mapTo(hashSetOf()) { it.ticket.catalog } shouldBe setOf(generation)
            }
        }
    }

    test("closing the realm during a run leaves no job running") {
        reruns(mapOf(first to record(name = "valid"))) {
            val leases = openCatalogLeases()
            commit(rename(first, "gated")).shouldBeCommitted()
            RerunGate.awaitEntered()

            val closed = waitingOn { close() }
            leases() shouldBe 1
            RerunGate.release()
            closed()
            leases() shouldBe 0
        }
    }

    test("a pass overtaken during discovery does not remove the instance of a newer resource") {
        reruns(seed) {
            DiscoveryGate.arm()
            commit(create(third)).shouldBeCommitted()
            DiscoveryGate.awaitEntered()
            commit(create(second)).shouldBeCommitted()
            eventually(10.seconds) { checks.findings().map { it.ticket.instance.label } shouldContain "name@second" }
            DiscoveryGate.release()
            settle()

            checks.findings().map { it.ticket.instance.label } shouldContain "name@second"
        }
    }

    test("a slow query does not block reading findings") {
        reruns(mapOf(first to record(name = "valid"))) {
            val before = checks.findings()
            commit(rename(first, "gated")).shouldBeCommitted()
            RerunGate.awaitEntered()

            CompletableFuture.supplyAsync { checks.findings() }.get(5, TimeUnit.SECONDS) shouldBe before
            RerunGate.release()
        }
    }

    test("a check stuck outside the graph does not hold back findings of a later commit") {
        reruns(mapOf(first to record(name = "valid"))) {
            commit(rename(first, "gated")).shouldBeCommitted()
            RerunGate.awaitEntered()
            commit(recount(first, -1)).shouldBeCommitted()

            eventually(10.seconds) { reportedByLabel() shouldContain ("count@first" to "Count is negative.") }
            RerunGate.release()
        }
    }

    test("a drain that is waiting ends when the runtime closes") {
        reruns(mapOf(first to record(name = "valid"))) {
            commit(rename(first, "gated")).shouldBeCommitted()
            RerunGate.awaitEntered()
            // The drain resumes on a real thread, so the wait for it counts real time, not the test's virtual clock.
            withContext(Dispatchers.Default) {
                val drained = async { checks.drain() }
                delay(200)
                drained.isCompleted shouldBe false

                val closed = waitingOn { checks.close() }
                withTimeout(5.seconds) { drained.await() }
                RerunGate.release()
                closed()
            }
        }
    }

    test("a reply lists a clean set its view outdates, and leaves out a check that has not run yet") {
        reruns(mapOf(first to record(name = "valid"))) {
            findings = checks::findings
            val reply = commit(rename(first, "gated"), create(second, name = "gated")).shouldBeCommitted()
            RerunGate.awaitEntered()
            RerunGate.release()

            reply.findings.single { it.ticket.instance.label == "name@first" }.status shouldBe FindingStatus.OUTDATED
            reply.findings.map { it.ticket.instance.label } shouldNotContain "name@second"
        }
    }

    test("publication of another generation releases its lease when a provider fails to retain") {
        val providers = TestCheckProviders(checksOf(30, RerunChecks).checks(), failOnRetain = 1)
        RealmFixture.of(rerunCatalog(providers), seed).use { realm ->
            val leases = realm.openCatalogLeases()
            realm.views.capture().use { earlier ->
                realm.owner.activateCatalog(rerunCatalog().lease(CatalogGeneration(value = "next")), {}, {})

                shouldThrow<IllegalStateException> { realm.checks.evaluateCapture(earlier.root) }.message shouldBe
                    "provider retain failed"
            }
            leases() shouldBe 0
            providers.openLeases.get() shouldBe 0
        }
    }

    test("after any value edit, every graph read equals a fresh computation, answer and evidence") {
        checkAll(search(seed = 5_310_227_101L, short = 5, fullLength = 120), Arb.list(graphEdits, 1..6)) { edits ->
            val start =
                mapOf(
                    GRAPH_NODES[0] to graphRecord(GRAPH_NODES[0], listOf(GRAPH_NODES[1])),
                    GRAPH_NODES[1] to graphRecord(GRAPH_NODES[1], emptyList()),
                )
            RealmFixture.of(GRAPH_CATALOG, start).use { realm ->
                realm.resources.keys.forEach { realm.liveNow(Reach(it)) }
                edits.forEach { edit ->
                    realm.apply(edit)
                    realm.resources.keys.forEach { node -> realm.liveNow(Reach(node)) shouldBe realm.freshNow(Reach(node)) }
                }
            }
        }
    }

    test("after any declaration edit, every graph read equals a fresh computation, answer and evidence") {
        checkAll(search(seed = 7_204_118_530L, short = 3, fullLength = 40), Arb.list(declarationEdits, 1..5)) { edits ->
            withSetup(setup("reruns-declarations") { formulaPage { smith("smith") } }, catalog = routeFixtureCatalog) { page ->
                val world = declarationWorld(page.named("smith"))
                val gone = mutableMapOf<ResourceId, AuthoringRecord>()
                declarationReads(world).forEach { liveNow(it) }
                edits.forEach { edit ->
                    apply(edit, world, gone)
                    declarationReads(world).forEach { read -> liveNow(read) shouldBe freshNow(read) }
                }
            }
        }
    }

    // Graph reads, through a query that reads as a check does.
    val x = ResourceId(value = "x")
    val y = ResourceId(value = "y")
    val z = ResourceId(value = "z")
    val w = ResourceId(value = "w")
    val chain =
        mapOf(
            x to graphRecord(x, listOf(y)),
            y to graphRecord(y, listOf(z)),
            z to graphRecord(z, emptyList()),
            w to graphRecord(w, emptyList()),
        )

    test("a commit between capture and pin never mixes two views") {
        RealmFixture.of(GRAPH_CATALOG, chain).use { realm ->
            realm.readNow(Reach(x)) shouldBe setOf(x, y, z)
            realm.views.unobservedPin { pinned ->
                realm.commit(relink(y, listOf(w))).shouldBeCommitted()

                // Read under the older pin: the answer of the pinned view, or a refusal as stale, never the newer links.
                val read = runCatching { pinned.reads.read(Reach(x)) }
                read.exceptionOrNull()?.shouldBeInstanceOf<StaleRevision>()
                read.getOrNull()?.shouldBe(setOf(x, y, z))
            }
            coroutineScope {
                val commits =
                    launch(Dispatchers.Default) {
                        repeat(100) { realm.commit(relink(y, if (it % 2 == 0) listOf(z) else listOf(w))).shouldBeCommitted() }
                    }
                while (commits.isActive) {
                    val read = runCatching { realm.liveAndFreshUnderOnePin(Reach(x)) }
                    read.exceptionOrNull()?.shouldBeInstanceOf<StaleRevision>()
                    read.getOrNull()?.let { (live, fresh) -> live shouldBe fresh }
                    yield()
                }
            }
            realm.liveAndFreshUnderOnePin(Reach(x)) shouldBe (setOf(x, y, w) to setOf(x, y, w))
        }
    }

    test("a commit that changes one link reruns LinksAt only at its two ends") {
        RealmFixture.of(GRAPH_CATALOG, chain, countsRuns = true).use { realm ->
            realm.readNow(Reach(x)) shouldBe setOf(x, y, z)
            val before = realm.graphRuns.linkReads()
            realm.commit(relink(y, listOf(w))).shouldBeCommitted()

            realm.readNow(Reach(x)) shouldBe setOf(x, y, w)
            realm.graphRuns.linkReads().grewFrom(before) shouldBe setOf(y, w)
        }
    }

    test("creating an unrelated resource keeps a graph read's result, and its evidence holds no resource ids fact") {
        RealmFixture.of(GRAPH_CATALOG, chain, countsRuns = true).use { realm ->
            realm.readNow(Reach(x))
            val before = realm.graphRuns.linkReads()
            realm
                .commit(
                    EditIntent.createCreateResource(
                        id = ResourceId(value = "v"),
                        record = graphRecord(ResourceId(value = "v"), emptyList()),
                    ),
                ).shouldBeCommitted()

            realm.readNow(Reach(x)) shouldBe setOf(x, y, z)
            realm.graphRuns.linkReads().grewFrom(before) shouldBe emptySet()
            realm.evidenceNow(Reach(x)).holdsResourceIds shouldBe false
        }
    }

    test("a check that read incoming links reruns when a link to it appears") {
        RealmFixture.of(GRAPH_CATALOG, chain, countsRuns = true).use { realm ->
            realm.readNow(Reach(w)) shouldBe setOf(w)
            val before = realm.graphRuns.runsOf(Reach(w))
            realm.commit(relink(z, listOf(w))).shouldBeCommitted()
            realm.readNow(Reach(w))

            realm.graphRuns.runsOf(Reach(w)) shouldBe before + 1
        }
    }

    // Content: hooks, formulas and values of content types, on a real Realm.
    val gold = declares { record { field("gold", intUse) } }
    val silver = declares { record("k1") { field("silver", intUse) } }

    test("a hook that throws during verification leaves later commits rerunning checks") {
        withSetup(setup("reruns-hook") { formulaPage { smith("throw") } }, catalog = hookCatalog()) { page ->
            errorCodesOn(page.named("throw")) shouldBe listOf("dynamic_failed")

            commit(rename(page.named("throw"), "mended")).shouldBeCommitted()
            errorCodesOn(page.named("throw")) shouldBe emptyList()
        }
    }

    test("a check that read a value of a content type reruns when the declaration on another resource changes") {
        withSetup(staticPage, catalog = routeFixtureCatalog, countsRuns = true) {
            val reward = commitTypeDefinition("Reward", gold).created()
            val user = commitRecordUser("first", reward, "gold" to DataValue.integer(1))
            val before = settledRuns()
            commit(setTypes(reward, silver)).shouldBeCommitted()
            settle()

            rerunSince(before).resources() shouldContain user
        }
    }

    test("a graph read over a content typed value reruns when a declaration changes") {
        withSetup(staticPage, catalog = routeFixtureCatalog, countsRuns = true) {
            val reward = commitTypeDefinition("Reward", gold).created()
            val user = commitRecordUser("first", reward, "gold" to DataValue.integer(1))
            judgedAt(user)
            val before = graphRuns.judgements()
            commit(setTypes(reward, silver)).shouldBeCommitted()
            judgedAt(user)

            graphRuns.judgements().grewFrom(before) shouldContain user
        }
    }

    test("a value edit that keeps a resource's links rejudges no other resource's links") {
        val page = setup("reruns-kept-links") { formulaPage { repeat(3) { definition("n$it", intUse, it) } } }
        withSetup(page, catalog = hookCatalog(), countsRuns = true) { seeded ->
            val edited = seeded.named("n0")
            val linked = resources.keys.filter { judgedAt(it).projections.isNotEmpty() }
            val before = graphRuns.judgements()
            commit(setVar(edited, intUse, plain(5))).shouldBeCommitted()
            linked.forEach { judgedAt(it) }

            linked.shouldNotBeEmpty()
            graphRuns.judgements().grewFrom(before) - edited shouldBe emptySet()
        }
    }

    test("a save right after another save judges only its own links") {
        val page = setup("reruns-back-to-back") { formulaPage { repeat(3) { definition("n$it", intUse, it) } } }
        withSetup(page, catalog = hookCatalog(), countsRuns = true) {
            val first = createEntry("first").also { commit(it).shouldBeCommitted() }.id
            val before = graphRuns.judgements()
            val second = createEntry("second").also { commit(it).shouldBeCommitted() }.id

            val judged = graphRuns.judgements().grewFrom(before)
            judged shouldContain second
            judged shouldNotContain first
        }
    }

    test("adding or removing an element marks no other resource's link judgement, however many elements the page holds") {
        suspend fun marksOf(elements: Int): Pair<Long, Long> {
            var marks = 0L to 0L
            val page = setup("reruns-element-links-$elements") { formulaPage { repeat(elements) { definition("n$it", intUse, it) } } }
            withSetup(page, catalog = hookCatalog()) {
                // Reading every judgement clears the marks earlier commits left, so each count below is the edit's own.
                suspend fun judgementsMarkedBy(edit: suspend () -> Unit): Long {
                    resources.keys.forEach { judgedAt(it) }
                    val before = marked("RowOf(LinkJudgements)")
                    edit()
                    return marked("RowOf(LinkJudgements)") - before
                }
                val created = createEntry("added")
                marks =
                    judgementsMarkedBy { commit(created).shouldBeCommitted() } to
                    judgementsMarkedBy { commit(delete(created.id)).shouldBeCommitted() }
            }
            return marks
        }

        marksOf(elements = 6) shouldBe marksOf(elements = 3)
    }

    test(
        "adding or removing an element costs the same graph work on a small page or one five times as large that formulas name, " +
            "discovery and link judgement included",
    ) {
        suspend fun costs(elements: Int): List<Long> {
            lateinit var costs: List<Long>
            val page =
                setup("reruns-page-size-$elements") {
                    formulaPage {
                        repeat(elements) { definition("n$it", intUse, it) }
                        repeat(elements) { formula("f$it", intUse, "n$it + 1") }
                    }
                }
            withSetup(page, catalog = hookCatalog()) {
                checks
                settle()
                // The first commit warms what commits read on the live graph; the gate is on the ones after it.
                commit(createEntry("warm")).shouldBeCommitted()
                settle()
                val created = createEntry("added")
                costs =
                    listOf(
                        graphWorkOf {
                            commit(created).shouldBeCommitted()
                            settle()
                        },
                        graphWorkOf { commitChecked(delete(created.id)) },
                    )
            }
            return costs
        }

        val small = costs(elements = cases(20, 100))
        costs(elements = cases(100, 500)).zip(small).forAll { (large, small) -> large shouldBeLessThanOrEqual small }
    }

    test("a declaration edit reruns no graph read that never reached a user of it") {
        withSetup(staticPage, catalog = routeFixtureCatalog, countsRuns = true) {
            val reward = commitTypeDefinition("Reward", gold).created()
            commitRecordUser("first", reward, "gold" to DataValue.integer(1))
            val bystander = createEntry("bystander").also { commit(it).shouldBeCommitted() }.id
            judgedAt(bystander)
            val before = graphRuns.judgements()
            commit(setTypes(reward, silver)).shouldBeCommitted()
            judgedAt(bystander)

            graphRuns.judgements().grewFrom(before) shouldNotContain bystander
        }
    }

    test("changing an alias reruns a graph read over its users") {
        withSetup(staticPage, catalog = routeFixtureCatalog, countsRuns = true) {
            val amount = commitTypeDefinition("Amount", plainType(intUse)).created()
            val user = commitDefinition("user", plainType(fieldKey(amount))) { plainVar(it.use, DataValue.integer(1)) }.created()
            judgedAt(user)
            val before = graphRuns.judgements()
            commit(setDefinitionValue(amount, plainVar(typeUse, DataValue.TypeUseWrapper(textUse)))).shouldBeCommitted()
            judgedAt(user)

            graphRuns.judgements().grewFrom(before) shouldContain user
        }
    }

    test("a formula naming an entry does not rerun a check over that entry's graph links") {
        withSetup(
            setup("reruns-formula-names") { formulaPage { smith("smith") } },
            catalog = routeFixtureCatalog,
            countsRuns = true,
        ) { page ->
            val smith = page.named("smith")
            graphLinksOf(smith)
            val runs = graphLinkRuns(smith)
            val giver = commitDefinition("giver", plainType(entryRef)) { computedVar(it.use, "smith", mapOf("smith" to smith)) }.created()

            usagesOf(smith) shouldContain giver
            graphLinksOf(smith) shouldNotContain giver
            graphLinkRuns(smith) shouldBe runs
        }
    }

    test("a commit's reply lists only the finding sets with something to show") {
        withSetup(staticPage, catalog = routeFixtureCatalog.copy(configurations = { listOf(notOneRule(it)) })) {
            findings = checks::findings
            lateinit var use: TypeUse
            val broken =
                commitDefinition("broken", plainType(intUse)) {
                    use = it.use
                    plainVar(it.use, DataValue.integer(1))
                }.created()
            val clean = commitDefinition("clean", plainType(intUse)) { plainVar(it.use, DataValue.integer(2)) }.created()
            settle()

            val reply = commit(setDefinitionValue(clean, plainVar(use, DataValue.integer(3)))).shouldBeCommitted()

            checks.findings().map { it.ticket.instance.location.resource } shouldContain clean
            reply.findings.map { it.ticket.instance.location.resource } shouldContain broken
            val cleanAndCurrent =
                reply.findings.filter { it.findings.isEmpty() && it.outcome == CheckOutcome.FINISHED && it.status == FindingStatus.CURRENT }
            cleanAndCurrent shouldBe emptyList()
        }
    }

    test("a finding set that turns clean leaves the next reply") {
        withSetup(staticPage, catalog = routeFixtureCatalog.copy(configurations = { listOf(notOneRule(it)) })) {
            findings = checks::findings
            lateinit var use: TypeUse
            val fixed =
                commitDefinition("fixed", plainType(intUse)) {
                    use = it.use
                    plainVar(it.use, DataValue.integer(1))
                }.created()
            val other = commitDefinition("other", plainType(intUse)) { plainVar(it.use, DataValue.integer(2)) }.created()
            errorCodesOn(fixed) shouldContain NOT_ONE

            commit(setDefinitionValue(fixed, plainVar(use, DataValue.integer(2)))).shouldBeCommitted()
            settle()
            val reply = commit(setDefinitionValue(other, plainVar(use, DataValue.integer(3)))).shouldBeCommitted()

            reply.findings.map { it.ticket.instance.location.resource } shouldNotContain fixed
        }
    }

    test("a portable rule over a content typed value reruns when the declaration changes") {
        withSetup(staticPage, catalog = routeFixtureCatalog.copy(configurations = { listOf(notOneRule(it)) })) {
            val amount = commitTypeDefinition("Amount", plainType(intUse)).created()
            val user = commitDefinition("user", plainType(fieldKey(amount))) { plainVar(it.use, DataValue.integer(1)) }.created()
            errorCodesOn(user) shouldContain NOT_ONE

            commit(setDefinitionValue(amount, plainVar(typeUse, DataValue.TypeUseWrapper(textUse)))).shouldBeCommitted()
            errorCodesOn(user) shouldNotContain NOT_ONE
        }
    }

    test("a graph read over Book.pages and Page.book sees each owning link once, with no projection problem") {
        withSetup(staticPage, catalog = routeFixtureCatalog) { page ->
            val book = singleOf(BookDefinition.id)
            val atBook = judgedAt(book)
            val atPage = judgedAt(page.resource)
            val joining = atBook.projections.filter { setOf(it.first, it.second) == setOf(book, page.resource) }

            joining.size shouldBe 1
            atPage.projections.filter { setOf(it.first, it.second) == setOf(book, page.resource) } shouldBe joining
            (atBook.problems + atBook.fit + atPage.problems + atPage.fit) shouldBe emptyList()
        }
    }

    test("a state reply marks a graph read finding outdated after a declaration commit") {
        withSetup(setup("reruns-usage-reply") { formulaPage { smith("smith") } }, catalog = routeFixtureCatalog) { page ->
            val smith = page.named("smith")
            val gift = commitTypeDefinition("Gift", declares { record { field("giver", entryRef) } }).created()
            commitRecordUser("first", gift, "giver" to contentLink(smith))
            val usages = findingOver(UsagesOf(smith))
            stateReply(listOf(usages)).single().status shouldBe FindingStatus.CURRENT

            commit(setTypes(gift, declares { record { field("giver", intUse) } })).shouldBeCommitted()

            stateReply(listOf(usages)).single().status shouldBe FindingStatus.OUTDATED
        }
    }
}
