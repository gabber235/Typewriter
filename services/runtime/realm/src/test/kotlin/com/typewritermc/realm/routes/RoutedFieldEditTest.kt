package com.typewritermc.realm.routes

import com.typewritermc.authoring.boundPaths
import com.typewritermc.authoring.edit.digest
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.authoring.FieldEdits
import com.typewritermc.events.Delivered
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.ServiceRouteScope
import com.typewritermc.protocol.transport.generated.authoringFieldCommit
import com.typewritermc.protocol.transport.generated.authoringSubmissionQuery
import com.typewritermc.protocol.transport.generated.memberNameQuery
import com.typewritermc.realm.edit.FieldEditAuthority
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.RealmStorage
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.CommunicatorRouter
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutes
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.BrokerClients
import com.typewritermc.services.libs.communicator.testing.NatsTestServer
import com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets
import com.typewritermc.services.libs.communicator.testing.onBroker
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureNameAskedDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import skirout.editor.v1.authoring.CommitFieldEditRequest
import skirout.editor.v1.authoring.CommitFieldEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.FieldEditAsk
import skirout.editor.v1.authoring.FieldEditBasis
import skirout.editor.v1.authoring.QueryAuthoringSubmissionRequest
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.event.FieldEditOutcome
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.record_id.RecordIdKey
import skirout.kernel.v1.resource_id.ResourceId
import skirout.service.v1.topology.GetMemberNameResponse
import java.util.UUID
import kotlin.time.Duration.Companion.milliseconds
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId
import skirout.kernel.v1.session_id.EngineId as WireEngineId

private const val FIELD_COMMIT = ".field.commit."

/** Who asks servers to fill fields. */
private const val USER = "player"

/**
 * The host's own client for filled fields over a real broker, admitted by a Realm that stores into SurrealDB. The realm
 * asks who is a member over the same broker.
 */
val RoutedFieldEditTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    val broker = testFixture { NatsTestServer.start() }
    val tutorial =
        setup("tutorial") {
            library {
                books.book("tutorial") {
                    title("Tutorial")
                    handle
                } to
                    books.book("copy") {
                        title("Copy")
                        handle
                    }
            }
        }

    /** Runs [test] with the host of a Realm that saved the tutorial. */
    fun hostTest(
        name: String,
        test: suspend FieldHost.() -> Unit,
    ) = test(name) {
        onBroker(broker().url) {
            withSetup(tutorial, RealmStorage.Surreal, routeFixtureCatalog) { (book, copy) ->
                val host = FieldHost(this, book.resource, copy.resource, this@onBroker)
                try {
                    host.start()
                    host.test()
                } finally {
                    host.stop()
                }
            }
        }
    }

    for ((lost, lose) in listOf<Pair<String, UnreliableTransport.() -> Unit>>(
        "reply" to { loseReplies(FIELD_COMMIT, 1) },
        "request" to { loseRequests(FIELD_COMMIT, 1) },
    )) {
        hostTest("a filled field whose first $lost is lost is saved once, for its user and by the host the broker names") {
            val before = realm.history().size
            val ask = asked()
            wire.lose()

            val outcome = gateway().fill(ask, "Steve")

            val commit = realm.history().first()
            outcome shouldBe FieldEditOutcome.createCommitted(commit = commit.id, at = titleOf(book))
            realm.history().size shouldBe before + 1
            commit.actor.principal shouldBe SkirPrincipalId(kind = PrincipalId.USER, id = USER)
            commit.actor.filled?.service shouldBe SkirPrincipalId(kind = PrincipalId.SERVICE, id = service)
            titleNow() shouldBe "Steve"
        }
    }

    hostTest("a save whose gateway never heard of it is found by its user, and the next gateway saves no second value") {
        val before = realm.history().size
        val ask = asked()
        wire.loseReplies(FIELD_COMMIT, 3)

        gateway().fill(ask, "Steve") shouldBe FieldEditOutcome.UNCERTAIN

        val commit = realm.history().first()
        fateOf(ask) shouldBe QueryAuthoringSubmissionResponse.CommittedWrapper(commit)
        gateway().fill(ask, "Alex") shouldBe FieldEditOutcome.createCommitted(commit = commit.id, at = titleOf(book))
        realm.history().size shouldBe before + 1
        titleNow() shouldBe "Steve"
    }

    hostTest("a filled field that never reached the realm has failed, and the next gateway can still save it") {
        val before = realm.history()
        val ask = asked()

        gateway(connected = false).fill(ask, "Steve").failure() shouldBe "realm_unavailable"

        realm.history() shouldBe before
        fateOf(ask) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED
        gateway().fill(ask, "Steve").shouldBeInstanceOf<FieldEditOutcome.CommittedWrapper>()
        titleNow() shouldBe "Steve"
    }

    for ((why, change) in listOf<Pair<String, FieldHost.() -> Unit>>(
        "for a user who left the organization" to { members = emptySet() },
        "from an engine that is no part of the realm" to { engines = mapOf("panel" to service) },
    )) {
        hostTest("a value $why is denied when it arrives, and saves nothing") {
            val before = realm.history()
            val ask = asked()
            change()

            gateway().fill(ask, "Steve").denial() shouldBe "not_permitted"

            realm.history() shouldBe before
            titleNow() shouldBe "Tutorial"
        }
    }

    for ((why, change) in listOf<Pair<String, suspend FieldHost.() -> Unit>>(
        "the backend does not answer" to { silenceBackend() },
        "the engines of the realm are unknown" to { engines = null },
    )) {
        hostTest("while $why, a filled field is not saved") {
            val before = realm.history()
            val ask = asked()
            change()

            gateway().fill(ask, "Steve").failure() shouldBe "unverified"

            realm.history() shouldBe before
            titleNow() shouldBe "Tutorial"
        }
    }

    hostTest("a service that does not run the realm fills no field, whichever user it names") {
        val before = realm.history()

        gateway(of = "other_host").fill(asked(), "Steve").denial() shouldBe "not_permitted"

        realm.history() shouldBe before
        titleNow() shouldBe "Tutorial"
    }

    hostTest("a value for another field than the event names is not sent") {
        gateway().fill(asked(), "Steve", at = titleOf(copy)).failure() shouldBe "wrong_field"

        wire.sent(FIELD_COMMIT) shouldBe 0
    }

    hostTest("a request for nobody, or whose event names no field or several, is invalid and saves nothing") {
        val before = realm.history()
        val ask = asked()
        val both = DataValue.record("one" to ask.event, "two" to ask.event)

        invalid(ask, user = " ") shouldBe listOf("invalid_submission")
        invalid(ask.copy(event = DataValue.UNIT)) shouldBe listOf("invalid_edit")
        invalid(ask.copy(event = DataValue.named(FixtureNameAskedDefinition.id.namedUse(), both))) shouldBe listOf("invalid_edit")

        realm.history() shouldBe before
    }
}

/** The service that runs [realm], with the backend that knows its members, on the broker of [clients]. */
private class FieldHost(
    val realm: RealmFixture,
    val book: ResourceId,
    val copy: ResourceId,
    private val clients: BrokerClients,
) {
    private val run = UUID.randomUUID().toString().replace("-", "")
    private val organization = "organization_$run"
    private val telemetry = TelemetryTestHarness.create()
    private val routers = mutableListOf<CommunicatorRouter>()

    /** No other test on the broker has this name, since a question about a member names no organization. */
    val service = "host_$run"

    @Volatile
    var members: Set<String> = setOf(USER)

    /** Which service runs each engine of the realm, or null while the host has not heard. */
    @Volatile
    var engines: Map<String, String>? = mapOf("paper" to "paper_host")

    lateinit var wire: UnreliableTransport
        private set

    suspend fun start() {
        wire = UnreliableTransport(clients.transport("_INBOX.$service."))
        val address = RealmRouteScope(organization, "realm")
        val connection = client(clients.transport("_INBOX.$service."))
        val authority = FieldEditAuthority(service, { engines }, connection)
        serve(client(clients.transport("_INBOX.backend.")), memberRoutes())
        serve(
            connection,
            communicatorRoutes { AuthoringRoutes(realm.owner, realm.views, { emptyList() }, authority, address = address).register(this) },
        )
    }

    suspend fun stop() = routers.forEach { it.stop() }

    /** From now on nobody answers who is a member. */
    suspend fun silenceBackend() {
        routers.first().stop()
    }

    private fun client(transport: MessageTransport) = Communicator(transport, telemetry.telemetry, ContextPropagators.noop())

    private suspend fun serve(
        connection: Communicator,
        routes: CommunicatorRoutes,
    ) {
        val router = connection.createRouter(routes, clients)
        router.start() shouldBe RouterResult.Success
        routers += router
    }

    /** What the backend answers a service about the members of its organization. */
    private fun memberRoutes(): CommunicatorRoutes =
        communicatorRoutes {
            unary(ServiceRouteScope(service).memberNameQuery) { call ->
                val asked = call.request.userId
                if (asked.table == "user" && (asked.key as RecordIdKey.StringWrapper).value in members) {
                    GetMemberNameResponse.createFound(name = null)
                } else {
                    GetMemberNameResponse.createNotFoundError()
                }
            }
        }

    fun titleOf(book: ResourceId): ValueLocation = ValueLocation.of(book, ValuePath.root.field("title"))

    fun titleNow(): String = realm.resources.getValue(book).text("title")

    /** What the panel sends when its user, who looks at what is saved now, wants a server to name the book. */
    fun asked(): FieldEditAsk {
        val at = titleOf(book)
        val seen = realm.prepare(listOf(EditIntent.createSetValue(at = at, value = DataValue.StringValueWrapper("any"))))
        val into =
            DataValue.named(
                StandardTypes.BoundPath.id.namedUse(listOf(ScalarKind.TEXT.use)),
                DataValue.ValueLocationWrapper(at),
            )
        return FieldEditAsk(
            key = "fill",
            basis = FieldEditBasis(catalog = seen.catalog, window = realm.owner.window, expectations = seen.expectations),
            event = DataValue.named(FixtureNameAskedDefinition.id.namedUse(), DataValue.record("into" to into)),
        )
    }

    /** What saves filled fields in one run of the panel engine [of] a service. One that is not [connected] has no session. */
    suspend fun gateway(
        of: String = service,
        connected: Boolean = true,
    ): FieldEdits {
        val transport = if (of == service) wire else clients.transport("_INBOX.$of.")
        val session = HostedMessagingSession(1, organization, client(transport), UnreachableKeyValueBuckets)
        return FieldEdits(
            MutableStateFlow(session.takeIf { connected }),
            "realm",
            of,
            scope = CoroutineScope(Job()),
            work = InFlightWork(),
            pause = 10.milliseconds,
        )
    }

    /** The codes the realm refuses [ask] with when its host sends it for [user]. */
    suspend fun invalid(
        ask: FieldEditAsk,
        user: String = USER,
    ): List<String> {
        val scope = RealmServiceRouteScope(organization, "realm", service)
        val value = DataValue.StringValueWrapper("Steve")
        val request = CommitFieldEditRequest(user = user, ask = ask, value = value, engine = WireEngineId(value = "paper"))
        return client(wire)
            .request(scope.authoringFieldCommit, scope, request)
            .shouldBeInstanceOf<CommunicationResult.Success<CommitFieldEditResponse>>()
            .value
            .shouldBeInstanceOf<CommitFieldEditResponse.InvalidErrorWrapper>()
            .value.diagnostics
            .map { it.code }
    }

    /** What the realm tells the user's own panel about [ask]. */
    suspend fun fateOf(ask: FieldEditAsk): QueryAuthoringSubmissionResponse {
        val panel = client(clients.transport("_INBOX.$USER.0123456789abcdef0123456789abcdef."))
        val scope = RealmActorRouteScope(organization, "realm", USER)
        val query = QueryAuthoringSubmissionRequest(key = ask.key, window = ask.basis.window, request = ask.digest())
        return panel
            .request(scope.authoringSubmissionQuery, scope, query)
            .shouldBeInstanceOf<CommunicationResult.Success<QueryAuthoringSubmissionResponse>>()
            .value
    }
}

/** What the user is told once a server gave [title] for [ask], as the field [at]. */
private suspend fun FieldEdits.fill(
    ask: FieldEditAsk,
    title: String,
    at: ValueLocation =
        ask.event
            .boundPaths()
            .single()
            .location,
): FieldEditOutcome = save(USER, ask, EngineId("paper"), Delivered.Filled(at, ScalarKind.TEXT.use, DataValue.StringValueWrapper(title)))

private fun FieldEditOutcome.failure(): String = shouldBeInstanceOf<FieldEditOutcome.FailedWrapper>().value.code

private fun FieldEditOutcome.denial(): String = shouldBeInstanceOf<FieldEditOutcome.DeniedWrapper>().value.code
