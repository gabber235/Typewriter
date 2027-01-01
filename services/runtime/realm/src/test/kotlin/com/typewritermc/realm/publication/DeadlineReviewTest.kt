package com.typewritermc.realm.publication

import com.typewritermc.engine.audiences.FormulaAudienceEntryDefinition
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.deadline
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.authoring.AuthoringViewDelta
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.storage.StoredCommit
import com.typewritermc.realm.storage.StoredDeadline
import com.typewritermc.realm.storage.StoredRuleRuntime
import com.typewritermc.realm.storage.StoredSubmission
import com.typewritermc.realm.storage.address
import com.typewritermc.realm.storage.execute
import com.typewritermc.realm.storage.ownerKey
import com.typewritermc.realm.storage.storedClock
import com.typewritermc.realm.testing.FormulaPageBuilder
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.refTo
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.filetransfer.blob.DigestAlgorithm
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.functionUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.publication.PublicationDiagnosticDetails
import skirout.editor.v1.publication.PublicationFailure
import skirout.editor.v1.publication.PublicationNotice
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.PublicationId
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Instant
import kotlin.time.TestTimeSource
import kotlin.time.toJavaDuration

private val CUSTOMER = Protagonist(PrincipalId("minecraft", "customer"))

/** A published realm that can save each of [books], the smithy as it is with a version of the event `finished` or without it. */
private class Counter(
    val fixture: PublicationFixture,
    private val runtime: StoredRuleRuntime,
    private val lease: RealmCatalogLease,
    val time: TestTimeSource,
    private val named: Map<String, ResourceId>,
    private val books: Map<Waits, Map<ResourceId, AuthoringRecord>>,
) {
    val event = named.getValue("finished")
    private var saved = books.getValue(Waits.NOT)
    private var writes = 0L

    fun save(waits: Waits) {
        val next = books.getValue(waits)
        val delta = AuthoringViewDelta(next.filter { (id, record) -> saved[id] != record }, removedResources = saved.keys - next.keys)
        fixture.views.install(fixture.views.prepare(delta))
        saved = next
    }

    suspend fun release() {
        val released = fixture.release()
        runtime.install(released.publication.value)
        drain()
    }

    /** Every compiled blob of the selected publication. */
    suspend fun blobs(): List<ArtifactDigest> =
        checkNotNull(fixture.results.selected()).outputs.map { ArtifactDigest(DigestAlgorithm.SHA_256, it.blob.digest) }

    /** The realm starts again and finds none of the bytes of what it published. */
    suspend fun restartWithoutBlobs(): List<ArtifactDigest> =
        blobs().also {
            it.forEach(fixture.blobs::remove)
            fixture.restart()
        }

    suspend fun drain() = withTimeout(30_000) { while (runtime.step()) Unit }

    /** The customer arrives, so their `ready` is in ten minutes. */
    suspend fun arrive() {
        val publication = checkNotNull(fixture.stored.publication())
        val values = fixture.execution.load(publication, lease)
        val codec = StoredCodec(values.catalog, values.bindings)
        val at = ValueLocation(resource = named.getValue("arrive"), path = VariableSubscriberFields.changes.path)
        val changes = values.read(at, mapOf("protagonist" to CUSTOMER)) as Changes
        val owner = codec.encode(CUSTOMER).ownerKey()
        val view = fixture.stored.view(publication, mapOf(owner to fixture.stored.admit(owner)))
        view.execute(codec, codec.encode(changes), WriteRun("arrive:${++writes}", fixture.clock.instant()), values)
        fixture.stored.commit(StoredSubmission("engine", writes), view.result()) shouldBe StoredCommit.Decided(Committed)
    }

    /** What waits for the moment in the customer's `ready`. */
    suspend fun jobs(): List<StoredDeadline> {
        val values = fixture.execution.load(checkNotNull(fixture.stored.publication()), lease)
        val variable = ResourceIdentity<Variable<Protagonist, Any>>(named.getValue("ready").toResourceId())
        val place = variableValue(variable, CUSTOMER).place
        return fixture.stored.deadlines(listOf(StoredCodec(values.catalog, values.bindings).wire(place).address()))
    }

    suspend fun review(): PublicationStatus {
        fixture.publisher.refresh()
        return fixture.publisher.views.value.status
    }

    suspend fun notices(): List<String> =
        review()
            .notices
            .map { (it as PublicationNotice.WarningWrapper).value }
            .filter { it.code == "deadline_moved" }
            .map { it.message }

    suspend fun blocker(): PublicationDiagnosticDetails =
        review()
            .shouldBeInstanceOf<PublicationStatus.BlockedWrapper>()
            .value.blockers.all
            .single()
            .details
}

/**
 * What the event `finished` waits for: the moment in `ready`, a minute later, the moment in `delivered`, what the
 * definition `patient` makes of the moment in `ready` with the [grace] another definition says, or that moment itself once
 * the audience the definition `stall` points at is called `open`.
 */
private enum class Waits(
    val variable: String?,
    val deadline: String = "value",
    val grace: Duration = 1.minutes,
    val unrelated: Int = 0,
    val stall: String = "shut",
    val welcome: Boolean = true,
    val beside: String = "others",
    val event: String = "finished",
) {
    NOT(null),
    READY("ready"),
    LATER("ready", "value + 1.minutes"),
    MOVED("delivered"),
    LENIENT("ready", "patient(value)"),
    MORE_LENIENT("ready", "patient(value)", grace = 2.minutes),
    UNRELATED("ready", "patient(value)", grace = 2.minutes, unrelated = 1),
    SHUT("ready", ONCE_OPEN),
    UNWELCOME("ready", ONCE_OPEN, welcome = false),
    BESIDE("ready", ONCE_OPEN, welcome = false, beside = "neighbours"),
    OPEN("ready", ONCE_OPEN, stall = "open", welcome = false),
    KEPT_SHUT("ready", ONCE_KEPT_OPEN),
    KEPT_OPEN("ready", ONCE_KEPT_OPEN, stall = "open"),
    NAMELESS("delivered", event = ""),
}

private const val ONCE_OPEN = "if (stall.name == \"open\") value else value + 1.hours"
private const val ONCE_KEPT_OPEN = "let kept = stall\nif (kept.name == \"open\") value else value + 1.hours"

private fun smithy(
    name: String,
    waits: Waits,
    named: MutableMap<String, ResourceId>,
) = setup(name) {
    library {
        books.book("smithy") {
            title("Smithy")
            val moment = ScalarKind.TIMESTAMP.use
            val variables = linkedMapOf<String, SetupHandle<StoredVariable>>()
            lateinit var guests: ResourceId
            pages.manifestPage("audiences") {
                elements.formulaAudienceEntry("others") {
                    this.name(waits.beside)
                    criterion(Var.Value(true))
                }
                guests =
                    elements
                        .formulaAudienceEntry("guests") {
                            this.name(waits.stall)
                            criterion(Var.Value(waits.welcome))
                        }.id
                        .toSkir()
            }
            pages.staticPage("stock") {
                with(FormulaPageBuilder(elements)) {
                    definition("grace", ScalarKind.DURATION.use, waits.grace)
                    val moment = ScalarKind.TIMESTAMP.use
                    formula("patient", functionUse(parameters = listOf("moment" to moment), result = moment), "moment + grace")
                    definition("price", intUse, waits.unrelated)
                    bound("stall", refTo(FormulaAudienceEntryDefinition.id.use()), "guests", mapOf("guests" to guests))
                }
                for (key in listOf("visits", "count")) {
                    variables[key] =
                        elements.variable<Protagonist, Int>(key, ProtagonistDefinition.id.use(), intUse) {
                            keys(perPlayer)
                            this.name(key)
                            holds(oneValue(intUse, Var.Value(0)))
                        }
                }
                for (key in listOf("ready", "delivered")) {
                    variables[key] =
                        elements.variable<Protagonist, Instant>(key, ProtagonistDefinition.id.use(), moment) {
                            keys(perPlayer)
                            this.name(key)
                            holds(oneValue(moment, Var.Value(Instant.fromEpochSeconds(0))))
                        }
                    named[key] = variables.getValue(key).id.toSkir()
                }
            }
            pages.sequencePage("events") {
                named["arrive"] =
                    elements
                        .variableEventEntry<Protagonist, Int>("arrive", ProtagonistDefinition.id.use(), intUse) {
                            this.name("arrive")
                            variable = variables.getValue("visits")
                            changes(Var.Computed(Formula("ready = now + 10.minutes")))
                        }.id
                        .toSkir()
                if (waits.variable != null) {
                    named["finished"] =
                        elements
                            .deadlineEventEntry<Protagonist, Instant>("finished", ProtagonistDefinition.id.use(), moment) {
                                this.name(waits.event)
                                variable = variables.getValue(waits.variable)
                                deadline(Var.Computed(Formula(waits.deadline)))
                                changes(Var.Computed(Formula("count += 1")))
                            }.id
                            .toSkir()
                }
            }
        }
    }
}

private suspend fun counter(
    name: String,
    body: suspend Counter.() -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
    val versions = Waits.entries.associateWith { smithy(name, it, named) }
    withSetup(versions.getValue(Waits.NOT), catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore))) {
        settle()
        val books = linkedMapOf(Waits.NOT to resources)
        Waits.entries.zipWithNext { from, to ->
            changeSetup(versions.getValue(from), versions.getValue(to))
            settle()
            books[to] = resources
        }
        val time = TestTimeSource()
        val lease = views.read { it.catalog.retain() } as RealmCatalogLease
        val fixture = PublicationFixture(books.getValue(Waits.NOT), catalog = lease, clock = time.storedClock())
        try {
            StoredRuleRuntime(
                fixture.stored,
                lease,
                published = { publication, held -> fixture.execution.load(publication, held) },
                clock = fixture.clock,
            ).use { runtime ->
                Counter(fixture, runtime, lease, time, named, books).body()
            }
        } finally {
            fixture.close()
        }
    }
}

/** What a creator is told before a release changes what the realm waits for. */
val DeadlineReviewTest by testSuite {
    test("an event the realm still has to run stays until its job is done, and the review notices that by itself") {
        counter("deadline-kept") {
            release()
            arrive()
            save(Waits.READY)
            release()

            val message =
                "`finished` still has to run for 1 stored value of `ready`. " +
                    "Let them finish or cancel them before it goes or uses another variable."
            save(Waits.MOVED)
            blocker().run { primary to this.message } shouldBe
                (ValueLocation(resource = event, path = DeadlineSubscriberFields.variable.path) to message)
            save(Waits.NAMELESS)
            blocker().message shouldBe message.replace("finished", "Deadline Event")
            save(Waits.NOT)
            blocker().message shouldBe message

            coroutineScope {
                fixture.publisher.start(this, emptyFlow())
                time += 10.minutes
                drain()
                withTimeout(30_000) { fixture.publisher.views.first { it.status is PublicationStatus.ReadyWrapper } }
                fixture.publisher.publish(fixture.ready().candidate).shouldBeInstanceOf<PublicationResult.Activated>()
                fixture.publisher.close()
            }
        }
    }

    test("a release says how many stored values an event it adds or edits will look at, and nothing about one that stays") {
        counter("deadline-counted") {
            release()
            arrive()
            val said = "`finished` will look at 1 stored value of `ready`, and runs at once where its deadline has already passed."
            save(Waits.READY)
            notices() shouldBe listOf(said)
            release()
            notices().shouldBeEmpty()
            save(Waits.LATER)
            notices() shouldBe listOf(said)
        }
    }

    test("a release says the same when an edited definition moves the deadline, and nothing when it edits another one") {
        counter("deadline-defined") {
            save(Waits.LENIENT)
            release()
            arrive()
            notices().shouldBeEmpty()
            save(Waits.MORE_LENIENT)
            notices() shouldBe
                listOf("`finished` will look at 1 stored value of `ready`, and runs at once where its deadline has already passed.")
            release()
            save(Waits.UNRELATED)
            notices().shouldBeEmpty()
        }
    }

    test("a release says the same when a field behind a reference moves the deadline, and an edit beside it keeps the job") {
        counter("deadline-referenced") {
            save(Waits.SHUT)
            release()
            arrive()
            val job = jobs().single()

            // Another field of what it points at, and the same field of something else.
            for (unrelated in listOf(Waits.UNWELCOME, Waits.BESIDE)) {
                save(unrelated)
                notices().shouldBeEmpty()
                release()
                jobs() shouldBe listOf(job)
            }

            save(Waits.OPEN)
            notices() shouldBe
                listOf("`finished` will look at 1 stored value of `ready`, and runs at once where its deadline has already passed.")
            release()
            val moved = jobs().single()
            moved.at shouldBe job.at - 1.hours.toJavaDuration()
            moved.arm shouldNotBe job.arm

            save(Waits.KEPT_SHUT)
            release()
            notices().shouldBeEmpty()
            save(Waits.KEPT_OPEN)
            notices().size shouldBe 1
        }
    }

    test("a restarted realm that lost the bytes of an unchanged release restores them, and says nothing about its events") {
        counter("deadline-restored") {
            save(Waits.READY)
            release()
            arrive()
            val job = jobs().single()
            val lost = restartWithoutBlobs()

            review()
                .shouldBeInstanceOf<PublicationStatus.CurrentWrapper>()
                .value.notices
                .shouldBeEmpty()
            lost.forEach { fixture.blobs.metadata(it).shouldBeInstanceOf<BlobResult.Success<*>>() }
            jobs() shouldBe listOf(job)

            time += 10.minutes
            drain()
            save(Waits.NOT)
            review().shouldBeInstanceOf<PublicationStatus.ReadyWrapper>()
        }
    }

    test("a restarted realm that lost the bytes of its release says what an edited event will look at, and publishes it") {
        counter("deadline-replaced") {
            save(Waits.READY)
            release()
            arrive()
            val job = jobs().single()
            restartWithoutBlobs()

            save(Waits.LATER)
            notices() shouldBe
                listOf("`finished` will look at 1 stored value of `ready`, and runs at once where its deadline has already passed.")
            release()
            jobs().single().at shouldBe job.at + 1.minutes.toJavaDuration()
            notices().shouldBeEmpty()
        }
    }

    test("a restarted realm that lost the bytes of its release still keeps an event with jobs to run") {
        counter("deadline-kept-without-bytes") {
            save(Waits.READY)
            release()
            arrive()
            val selected = fixture.stored.publication()
            restartWithoutBlobs()

            for (without in listOf(Waits.MOVED, Waits.NOT)) {
                save(without)
                blocker().code shouldBe "deadline_still_waiting"
            }
            fixture.stored.publication() shouldBe selected
        }
    }

    test("a restarted realm does not review against released bytes that are damaged") {
        counter("deadline-damaged") {
            save(Waits.READY)
            release()
            arrive()
            blobs().forEach { fixture.blobs.replace(it, byteArrayOf(1)) }
            fixture.restart()

            save(Waits.LATER)
            review()
                .shouldBeInstanceOf<PublicationStatus.UnavailableWrapper>()
                .value.failure shouldBe
                PublicationFailure.EvaluationInterruptedWrapper("Failed requirement.")
        }
    }

    test("a value that starts waiting while its event is being removed keeps the event") {
        counter("deadline-raced") {
            save(Waits.READY)
            release()
            val selected = fixture.stored.publication()
            save(Waits.NOT)
            review().shouldBeInstanceOf<PublicationStatus.ReadyWrapper>()
            arrive()

            fixture.publisher
                .publish(fixture.ready().candidate)
                .shouldBeInstanceOf<PublicationResult.Blocked>()
                .blockers.all
                .single()
                .details.code shouldBe "deadline_still_waiting"
            fixture.stored.publication() shouldBe selected
            blocker().code shouldBe "deadline_still_waiting"
        }
    }

    test("a publication without an event that values wait for cannot go in, whoever installs it") {
        counter("deadline-guarded") {
            save(Waits.READY)
            release()
            arrive()
            val selected = checkNotNull(fixture.results.selected())

            shouldThrow<IllegalStateException> {
                fixture.installElsewhere(selected.copy(publication = PublicationId(value = "without")))
            }.message shouldBe "Stored values started waiting for an event this publication no longer has"
            fixture.results.selected() shouldBe selected
        }
    }
}
