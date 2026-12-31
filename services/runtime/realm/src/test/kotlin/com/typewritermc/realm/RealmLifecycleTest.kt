package com.typewritermc.realm

import build.skir.Serializer
import com.surrealdb.Surreal
import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.authoring.of
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.CatalogContributions
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.OwnedTypeDeclaration
import com.typewritermc.discovery.ProviderOrigin
import com.typewritermc.discovery.assemble
import com.typewritermc.discovery.contributionKey
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.calendarEventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.schedule
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.extensions.basic.time.FixedInterval
import com.typewritermc.formula.Var
import com.typewritermc.game.GameDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ContributionName
import com.typewritermc.imprint.ContributionSourceId
import com.typewritermc.imprint.ProducerId
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.TaxonomyDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.artifact.PublishResult
import com.typewritermc.loader.api.artifact.PublishSharedArtifact
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.artifact.SharedArtifactCatalog
import com.typewritermc.loader.api.artifact.SharedArtifactId
import com.typewritermc.loader.api.artifact.SharedArtifactProvenance
import com.typewritermc.loader.api.artifact.SharedArtifactRevision
import com.typewritermc.loader.api.artifact.SharedCatalogRevision
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringPublish
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.realm.catalog.RealmCatalogIncarnation
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.catalog.installTestCatalog
import com.typewritermc.realm.catalog.testCatalogIncarnation
import com.typewritermc.realm.edit.SurrealAuthoringStorage
import com.typewritermc.realm.operation.PreparationEvaluator
import com.typewritermc.realm.publication.StagedEngineImplementationSource
import com.typewritermc.realm.storage.CalendarSubscription
import com.typewritermc.realm.storage.RealmDatabaseProvider
import com.typewritermc.realm.storage.SchemaMigrator
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.realm.storage.address
import com.typewritermc.realm.storage.encodeTrail
import com.typewritermc.realm.storage.inTransaction
import com.typewritermc.realm.storage.startLinks
import com.typewritermc.realm.storage.transactionAdmission
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmWire
import com.typewritermc.realm.testing.RemoteSetupEditor
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.publicationView
import com.typewritermc.searches.SavedSearchesDefinition
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportDelivery
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobMetadata
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.filetransfer.blob.StoreResult
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.MainSpanScope
import com.typewritermc.services.libs.telemetry.mainSpan
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.services.libs.utils.FakeDelayScheduler
import com.typewritermc.services.libs.utils.RetryPolicy
import com.typewritermc.setup.setup
import com.typewritermc.stored.StoredCodec
import com.typewritermc.testkit.fieldDeclaration
import com.typewritermc.testkit.origin
import com.typewritermc.testkit.recordType
import com.typewritermc.testkit.setup.SetupApplier
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.namedUse
import com.typewritermc.types.payload
import com.typewritermc.types.qualified
import com.typewritermc.types.requireValid
import com.typewritermc.types.template
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.ints.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.QueryAuthoringStateRequest
import skirout.editor.v1.authoring.QueryAuthoringStateResponse
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.catalog.CatalogFetchRequest
import skirout.editor.v1.catalog.CatalogFetchResult
import skirout.editor.v1.publication.EngineImplementationInputs
import skirout.editor.v1.publication.PublicationActivationPhase
import skirout.editor.v1.publication.PublicationCandidateId
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.publication.PublishAuthoringRequest
import skirout.editor.v1.publication.PublishAuthoringResponse
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.InputToken
import skirout.editor.v1.type_catalog.PublicationId
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.TimeUnit
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** A market whose offer rotates each hour while it is [open], and the ids of its variable and of its event. */
private fun market(open: Boolean) =
    setup("market") {
        library {
            books.book("market") {
                title("Market")
                val rotations =
                    pages.staticPage("stock") {
                        elements
                            .variable<Unit, Int>("rotations", ScalarKind.UNIT.use, intUse) {
                                name("rotations")
                                holds(oneValue(intUse, Var.Value(0)))
                            }.id
                    }
                val rotate =
                    pages.sequencePage("events") {
                        if (!open) return@sequencePage null
                        elements
                            .calendarEventEntry("rotate") {
                                name("rotate")
                                schedule(FixedInterval(1.hours))
                                changes(Var.Computed(boundFormula("rotations += 1", mapOf("rotations" to rotations.toSkir()))))
                            }.id
                    }
                rotations to rotate
            }
        }
    }

/** The candidate that is ready to be published, once everything saved is judged. */
private suspend fun RealmWire.candidate(): PublicationCandidateId =
    eventually(20.seconds) {
        publicationView()
            ?.status
            .shouldBeInstanceOf<PublicationStatus.ReadyWrapper>()
            .value.candidate
    }

private suspend fun RealmWire.publish(candidate: PublicationCandidateId): PublicationId =
    call(RealmRouteScope::authoringPublish, PublishAuthoringRequest(candidate = candidate))
        .shouldBeInstanceOf<PublishAuthoringResponse.ActivatedWrapper>()
        .value.publication

/** What led to the work that waits. The workers cannot read work with a [trail] that is none, and keep trying. */
private fun Surreal.setTrail(trail: String) {
    inTransaction { it.query("UPDATE stored_work SET led = \$trail;", mapOf("trail" to trail)).take(0) }
}

@OptIn(ExperimentalCoroutinesApi::class)
val RealmLifecycleTest by testSuite {
    /** Every request subject a started Realm answers for the fixture organization and Realm. */
    val realmRoutes =
        listOf(
            "editor.catalog.fetch",
            "editor.catalog.invalidate",
            "editor.creation.prepare",
            "user.*.editor.presentation.search.*",
            "user.*.editor.presentation.search.*.cancel",
            "editor.capability.computation.invoke",
            "editor.capability.command.invoke",
            "editor.resources.inspect",
            "editor.resources.operations.resolve",
            "editor.resources.drops.resolve",
            "editor.resources.actions.prepare",
            "editor.authoring.state.query",
            "editor.authoring.edit.commit.user.*",
            "editor.authoring.edit.commit.service.*",
            "editor.authoring.edit.undo.user.*",
            "editor.authoring.edit.undo.service.*",
            "editor.authoring.submission.query.user.*",
            "editor.authoring.submission.query.service.*",
            "editor.authoring.history.query",
            "editor.authoring.type.preview",
            "editor.authoring.type.commit",
            "editor.collection.read",
            "editor.formula.complete",
            "editor.formula.display",
            "editor.formula.explain",
            "editor.formula.fix",
            "editor.formula.types",
            "editor.content.types",
            "editor.authoring.compiled.query",
            "editor.authoring.compiled.status.query",
            "editor.authoring.publish",
            "editor.authoring.publication.query",
            "editor.authoring.publication.watch",
            "stored.commit.service.*",
            "stored.follow.service.*",
            "stored.purge.service.*",
        ).map { "service.to.realm.organization.organization.realm.$it" }.toSet()

    test("catalog activation completes before Realm routes are exposed") {
        runTest {
            val activationStarted = CompletableDeferred<Unit>()
            val finishActivation = CompletableDeferred<Unit>()
            val fixture =
                RealmLifecycleFixture(this) { _, _ ->
                    activationStarted.complete(Unit)
                    finishActivation.await()
                    error("catalog activation failed")
                }
            val session = fixture.session(1)
            fixture.messaging.value = session.session

            val startup = async { runCatching { fixture.start() } }
            activationStarted.await()

            fixture.databaseOpen shouldBe true
            startup.isCompleted shouldBe false
            session.transport.activeSubscriptionCount shouldBe 0

            finishActivation.complete(Unit)
            startup.await().exceptionOrNull()?.message shouldBe "catalog activation failed"
            fixture.databaseOpen shouldBe false
            session.transport.activeSubscriptionCount shouldBe 0
            fixture.close()
        }
    }

    test("a Realm finishes starting while a check is blocked") {
        runTest {
            RealmCheckGate.reset()
            val fixture = RealmLifecycleFixture(this, catalog = blockedCheckCatalog("blocked_check"))
            try {
                val session = fixture.session(1)
                fixture.messaging.value = session.session

                // The check is released only after start returns, so a start that waited for checks never returns.
                fixture.start()

                RealmCheckGate.entered.await(10, TimeUnit.SECONDS) shouldBe true
                session.transport.activeRealmRoutes() shouldBe realmRoutes
            } finally {
                RealmCheckGate.release.countDown()
                fixture.close()
            }
        }
    }

    test("a started Realm counts its check graph's work by query kind in telemetry") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                fixture.messaging.value = fixture.session(1).session
                fixture.start()

                withContext(Dispatchers.Default) {
                    eventually(10.seconds) {
                        fixture.counts(
                            "typewriter.realm.graph_work",
                            listOf("query.kind", "graph.work"),
                        )[listOf("RealmSubjects", "computed")] shouldBe
                            1L
                    }
                }
            } finally {
                fixture.close()
            }
        }
    }

    test("startup waits until Realm responders are registered") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val startup = async { fixture.start() }
                runCurrent()

                fixture.databaseOpen shouldBe true
                startup.isCompleted shouldBe false

                val session = fixture.session(1)
                fixture.messaging.value = session.session
                runCurrent()

                startup.await()
                session.transport.activeRealmRoutes() shouldBe realmRoutes
            } finally {
                fixture.close()
            }
        }
    }

    test("a stopped Realm stops its routes and serves them again when started on the same staging") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val session = fixture.session(1)
                fixture.messaging.value = session.session
                fixture.start()

                fixture.stop()
                session.transport.activeRealmRoutes() shouldBe emptySet()
                fixture.databaseOpen shouldBe false

                fixture.start()
                session.transport.activeRealmRoutes() shouldBe realmRoutes
            } finally {
                fixture.close()
            }
        }
    }

    test("messaging replacement preserves the Realm runtime and swaps routers") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val first = fixture.session(1)
                fixture.messaging.value = first.session
                fixture.start()
                runCurrent()
                val routeCount = first.transport.activeSubscriptionCount
                routeCount shouldBeGreaterThan 0

                val second = fixture.session(2)
                fixture.messaging.value = second.session
                runCurrent()

                fixture.databaseOpen shouldBe true
                first.transport.activeSubscriptionCount shouldBe 0
                second.transport.activeSubscriptionCount shouldBe routeCount
            } finally {
                fixture.close()
            }
        }
    }

    test("failed router replacement closes the old router before retry succeeds") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val first = fixture.session(1)
                fixture.messaging.value = first.session
                fixture.start()
                runCurrent()
                val routeCount = first.transport.activeSubscriptionCount

                val second = fixture.session(2)
                second.transport.failNextSubscribe(TransportError.Unavailable(IllegalStateException("not ready")))
                fixture.messaging.value = second.session
                runCurrent()

                first.transport.activeSubscriptionCount shouldBe 0
                second.transport.activeSubscriptionCount shouldBe 0
                fixture.delayScheduler.awaitRequest() shouldBe 1.seconds
                fixture.delayScheduler.resume()
                runCurrent()

                first.transport.activeSubscriptionCount shouldBe 0
                second.transport.activeSubscriptionCount shouldBe routeCount
            } finally {
                fixture.close()
            }
        }
    }

    test("terminal route loss is retried within the active messaging session") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val session = fixture.session(1)
                fixture.messaging.value = session.session
                fixture.start()
                val routeCount = session.transport.activeSubscriptionCount

                session.transport.deliver(
                    com.typewritermc.services.libs.communicator.transport.TransportDelivery.Failure(
                        TransportError.Unavailable(IllegalStateException("connection lost")),
                    ),
                )
                runCurrent()

                session.transport.activeSubscriptionCount shouldBe 0
                fixture.delayScheduler.awaitRequest() shouldBe 1.seconds
                fixture.delayScheduler.resume()
                runCurrent()

                session.transport.activeSubscriptionCount shouldBe routeCount
            } finally {
                fixture.close()
            }
        }
    }

    test("disconnect closes responders and reconnect installs one replacement") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val first = fixture.session(1)
                fixture.messaging.value = first.session
                fixture.start()
                val routeCount = first.transport.activeSubscriptionCount

                fixture.messaging.value = null
                runCurrent()
                first.transport.activeSubscriptionCount shouldBe 0

                val second = fixture.session(2)
                fixture.messaging.value = second.session
                runCurrent()
                second.transport.activeSubscriptionCount shouldBe routeCount

                val third = fixture.session(3)
                fixture.messaging.value = third.session
                runCurrent()
                second.transport.activeSubscriptionCount shouldBe 0
                third.transport.activeSubscriptionCount shouldBe routeCount
            } finally {
                fixture.close()
            }
        }
    }

    test("replacement cancellation closes the superseded router without duplicates") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            try {
                val closeStarted = Channel<Unit>(Channel.UNLIMITED)
                val allowClose = Channel<Unit>(Channel.UNLIMITED)
                val first = fixture.session(1)
                first.transport.closeSubscriptionWith(1) {
                    closeStarted.send(Unit)
                    allowClose.receive()
                }
                fixture.messaging.value = first.session
                fixture.start()
                val routeCount = first.transport.activeSubscriptionCount

                val second = fixture.session(2)
                fixture.messaging.value = second.session
                closeStarted.receive()

                val third = fixture.session(3)
                fixture.messaging.value = third.session
                allowClose.send(Unit)
                runCurrent()

                first.transport.activeSubscriptionCount shouldBe 0
                second.transport.activeSubscriptionCount shouldBe 0
                third.transport.activeSubscriptionCount shouldBe routeCount
            } finally {
                fixture.close()
            }
        }
    }

    test("shutdown closes every Realm responder") {
        runTest {
            val fixture = RealmLifecycleFixture(this)
            val session = fixture.session(1)
            fixture.messaging.value = session.session
            fixture.start()

            fixture.close()

            session.transport.activeSubscriptionCount shouldBe 0
            fixture.databaseOpen shouldBe false
        }
    }

    test("a Realm that is stopped while a delete waits for a running moment finishes both first") {
        // A release waits for a moment in real time, which a test on virtual time would skip.
        withContext(Dispatchers.Default) {
            val catalog =
                RealmCatalog(
                    artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("typewritermc:basic", FixedInterval::class)),
                )
            val fixture = RealmLifecycleFixture(this, catalog = catalog.incarnation("lifecycle_stop"))
            try {
                val session = fixture.session(1)
                fixture.messaging.value = session.session
                fixture.start()
                val wire = fixture.wire(session)
                val database = fixture.database
                val stored = StoredRepository(database)
                val open = market(open = true)
                val (rotations, rotate) = open.handles
                val schedule = CalendarSubscription(ResourceIdentity<Entry>(checkNotNull(rotate))).encoded

                RemoteSetupEditor(wire, catalog.realm + catalog.artifacts).use { editor ->
                    val author = SetupApplier(editor)
                    author.apply(open)
                    val published = wire.publish(wire.candidate())
                    val waiting = eventually(10.seconds) { stored.slots(setOf(schedule)).values.single() }
                    author.change(from = open, to = market(open = false))
                    val candidate = wire.candidate()

                    synchronized(transactionAdmission(database)) {
                        stored.advance(published.value, waiting, waiting, passed = waiting.deadline.at) shouldBe true
                        database.setTrail("held")
                    }
                    val deleted = async { wire.publish(candidate) }
                    eventually(4.seconds) {
                        wire
                            .publicationView()
                            ?.status
                            .shouldBeInstanceOf<PublicationStatus.PublishingWrapper>()
                            .value.phase shouldBe PublicationActivationPhase.ACTIVATING
                    }

                    lateinit var left: Pair<Int, String?>
                    var stock: DataValue? = null
                    val codec = catalog.activate("reader").lease.let { StoredCodec(it.checked, it.nativeBindings) }
                    val place = codec.wire(variableValue(ResourceIdentity<Variable<Unit, Int>>(rotations), Unit).place).address()
                    fixture.beforeDatabaseCloses = {
                        left = stored.slots(setOf(schedule)).size + stored.work(10).size to stored.publication()
                        stock = stored.get(place)?.let(DataValue.serializer::fromJson)
                    }
                    val stop = launch { fixture.stop() }
                    // Workers that are stopped before the release are gone by then, and nobody finishes the moment.
                    delay(500.milliseconds)
                    database.setTrail(encodeTrail(emptySet()))
                    eventually(4.seconds) { stored.startLinks(codec) shouldHaveSize 1 }

                    val publication = deleted.await()
                    stop.join()
                    left shouldBe (0 to publication.value)
                    stock shouldBe DataValue.IntegerWrapper("1")
                }
            } finally {
                fixture.close()
            }
        }
    }

    test("Realm start provisions the realm root and one instance of every section") {
        runTest {
            val incarnation = RealmCatalog().incarnation("lifecycle-structure")
            val fixture = RealmLifecycleFixture(this, catalog = incarnation)
            try {
                val session = fixture.session(1)
                fixture.messaging.value = session.session
                fixture.start()

                val response =
                    fixture.request(
                        session,
                        "editor.authoring.state.query",
                        QueryAuthoringStateRequest(
                            generation = incarnation.assembly.checked.generation,
                            scope = AuthoringScope.WHOLE,
                        ),
                        QueryAuthoringStateRequest.serializer,
                        QueryAuthoringStateResponse.serializer,
                    ) as QueryAuthoringStateResponse.StateWrapper
                val state =
                    response.value
                state.resources
                    .map {
                        it.content
                            .requireValid()
                            .configuration.definition
                    }.sortedBy { it.toString() } shouldBe
                    listOf(
                        RealmRootDefinition.id,
                        ConfigurationsDefinition.id,
                        GameDefinition.id,
                        LibraryDefinition.id,
                        SavedSearchesDefinition.id,
                        TaxonomyDefinition.id,
                    ).sortedBy { it.toString() }
            } finally {
                fixture.close()
            }
        }
    }

    test("Realm startup preserves unavailable authored data while serving unrelated resources") {
        runTest {
            val valid = TypeDefinitionId.qualified("lifecycle", "valid")
            val unavailable = TypeDefinitionId.qualified("lifecycle", "unavailable")
            val availableResource = ResourceId(value = "available")
            val unavailableResource = ResourceId(value = "unavailable")
            val availableRecord =
                AuthoringRecord.of(
                    TypeSelection.of(valid.namedUse()),
                    mapOf("name" to DataValue.StringValueWrapper("Book")),
                )
            val unavailableRecord =
                AuthoringRecord.of(
                    TypeSelection.of(unavailable.namedUse()),
                    mapOf("legacy" to DataValue.StringValueWrapper("preserved")),
                )
            val resources = mapOf(availableResource to availableRecord, unavailableResource to unavailableRecord)
            val unavailableDefinition = recordType(unavailable, fieldDeclaration(unavailable, "legacy", ScalarKind.TEXT.template))
            val incarnation =
                testCatalogIncarnation(
                    "lifecycle_isolation",
                    CatalogContributions(
                        declarations =
                            listOf(
                                OwnedTypeDeclaration(
                                    origin("valid"),
                                    recordType(valid, fieldDeclaration(valid, "name", ScalarKind.TEXT.template)),
                                ),
                                OwnedTypeDeclaration(origin("unavailable_first"), unavailableDefinition),
                                OwnedTypeDeclaration(origin("unavailable_second"), unavailableDefinition),
                            ),
                    ),
                )
            val fixture =
                RealmLifecycleFixture(
                    this,
                    catalog = incarnation,
                    initialSeed = AuthoringSeed(resources),
                )
            try {
                val session = fixture.session(1)
                fixture.messaging.value = session.session
                fixture.start()

                val catalogResult =
                    fixture.request(
                        session,
                        "editor.catalog.fetch",
                        CatalogFetchRequest(expectedGeneration = null),
                        CatalogFetchRequest.serializer,
                        CatalogFetchResult.serializer,
                    ) as CatalogFetchResult.CatalogWrapper
                val catalog =
                    catalogResult.value
                catalog.generation.value shouldBe incarnation.assembly.checked.generation.value
                catalog.types.map { it.definition.requireValid().id }.containsAll(listOf(valid, unavailable)) shouldBe
                    true

                val snapshotResult =
                    fixture.request(
                        session,
                        "editor.authoring.state.query",
                        QueryAuthoringStateRequest(
                            generation = incarnation.assembly.checked.generation,
                            scope = AuthoringScope.WHOLE,
                        ),
                        QueryAuthoringStateRequest.serializer,
                        QueryAuthoringStateResponse.serializer,
                    ) as QueryAuthoringStateResponse.StateWrapper
                val snapshot =
                    snapshotResult.value
                snapshot.resources.associate { resource ->
                    resource.id.value to resource.content.requireValid()
                } shouldBe
                    mapOf(
                        availableResource.value to availableRecord,
                        unavailableResource.value to unavailableRecord,
                    )
            } finally {
                fixture.close()
            }
        }
    }
}
