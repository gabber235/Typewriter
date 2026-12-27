package com.typewritermc.realm.routes

import com.typewritermc.authoring.AuthoringUnavailable
import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.EditBaseline
import com.typewritermc.authoring.EditContext
import com.typewritermc.authoring.EditOutcome
import com.typewritermc.authoring.EditReads
import com.typewritermc.authoring.SavedState
import com.typewritermc.authoring.SubmissionFate
import com.typewritermc.authoring.draft
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.authoring.AuthoringConnection
import com.typewritermc.engine.authoring.AuthoringTimings
import com.typewritermc.engine.authoring.RoutedAuthoring
import com.typewritermc.identity.PrincipalId
import com.typewritermc.library.BookDraftType
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringChanged
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.edit.FieldEditAuthority
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.RealmStorage
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.services.libs.communicator.address.AddressPattern
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.NatsTestServer
import com.typewritermc.services.libs.communicator.testing.onBroker
import com.typewritermc.services.libs.communicator.transfer.TransportLimits
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.SubscriptionOptions
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.communicator.transport.TransportResult
import com.typewritermc.services.libs.communicator.transport.TransportSubscription
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.fixtureTimelinePage
import com.typewritermc.types.toResourceId
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import skirout.editor.v1.authoring.AuthoringChanged
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

private const val COMMIT = ".edit.commit."
private const val LOOKUP = ".submission.query."
private const val STATE = ".state.query"

/** EDIT-1 from an engine: the engine's own client over a real broker, admitted by a Realm that stores into SurrealDB. */
val RoutedAuthoringTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    val broker = testFixture { NatsTestServer.start() }
    val tutorial =
        setup("tutorial") {
            library {
                books.book("tutorial") {
                    title("Tutorial")
                    handle to pages.fixtureTimelinePage("first") { handle }
                } to
                    books.book("copy") {
                        title("Copy")
                        handle
                    }
            }
        }

    /** Runs [test] with an engine connected to a Realm that saved the tutorial. */
    fun engineTest(
        name: String,
        timings: AuthoringTimings = AuthoringTimings(refresh = 1.hours),
        test: suspend EngineAuthoring.(book: ResourceId, page: ResourceId) -> Unit,
    ) = test(name) {
        onBroker(broker().url) {
            withSetup(tutorial, RealmStorage.Surreal, routeFixtureCatalog) { (tutorial, copy) ->
                val (book, page) = tutorial
                val realm = this
                val organization = "organization_${UUID.randomUUID().toString().replace("-", "")}"
                val address = RealmRouteScope(organization, "realm")
                val telemetry = TelemetryTestHarness.create()

                fun client(transport: MessageTransport) = Communicator(transport, telemetry.telemetry, ContextPropagators.noop())
                val server = client(transport("_INBOX.realm."))
                val fieldEdits = FieldEditAuthority("realm_host", { null }, server)
                RealmCatalogStore().use { catalogs ->
                    catalogs.replace(routeFixtureCatalog.incarnation(generation.value))
                    val router =
                        server.createRouter(
                            communicatorRoutes {
                                AuthoringRoutes(owner, views, { emptyList() }, fieldEdits, address = address).register(this)
                                EditorCatalogRoutes(
                                    RetainedRealmEditorCatalogSource(catalogs),
                                    UnusedInitialization,
                                    address,
                                ).register(this)
                            },
                            this@onBroker,
                        )
                    router.start() shouldBe RouterResult.Success
                    try {
                        val wire = UnreliableTransport(transport("_INBOX.engine_one."))
                        val bindings = catalogs.captureCurrent().use { it.nativeBindings }
                        val connections = MutableStateFlow<AuthoringConnection?>(AuthoringConnection(organization, client(wire)))
                        val authoring =
                            RoutedAuthoring(connections, "realm", "engine_one", bindings, scope = this@onBroker, timings = timings)
                        val hint =
                            suspend {
                                server.publish(address.authoringChanged, address, AuthoringChanged.partial(generation = generation))
                                Unit
                            }
                        EngineAuthoring(realm, authoring, wire, connections, copy.resource, hint).test(book.resource, page.resource)
                    } finally {
                        router.stop()
                    }
                }
            }
        }
    }

    engineTest("an edit an engine makes is saved once, in the name of its service for the player who made it") { book, _ ->
        val before = realm.history().size
        val player = PrincipalId(PrincipalId.MINECRAFT, "steve")

        val outcome = retitle(authoring.read(setOf(book)), book, "Captured", player)

        val commit = realm.history().first()
        outcome shouldBe EditOutcome.Committed("Tutorial", commit.id.value)
        commit.actor.principal shouldBe SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_one")
        commit.actor.initiatedBy shouldBe SkirPrincipalId(kind = PrincipalId.MINECRAFT, id = "steve")
        realm.history().size shouldBe before + 1
        titleNow(book) shouldBe "Captured"
    }

    engineTest("an edit on a baseline someone changed since is refused with what is saved now, and saves nothing") { book, _ ->
        val grabbed = authoring.read(setOf(book))
        rename(book, "Concurrent")
        val before = realm.history()

        val refused = retitle(grabbed, book, "Captured").shouldBeInstanceOf<EditOutcome.Refused>()

        refused.conflicts.shouldNotBeEmpty()
        refused.conflicts.toString() shouldContain "Concurrent"
        realm.history() shouldBe before
        titleNow(book) shouldBe "Concurrent"
    }

    engineTest("a value read when a gesture started refuses its edit once someone changed it, wherever the edit writes") { book, _ ->
        val gesture = authoring.read(setOf(book, copy)).reads()
        val grabbed = gesture.titleOf(book)
        rename(book, "Concurrent")
        val before = realm.history()

        val refused = authoring.edit(gesture) { BookDraftType.draft(copy).value().setTitle(grabbed) }

        refused.shouldBeInstanceOf<EditOutcome.Refused>().conflicts.toString() shouldContain "Concurrent"
        realm.history() shouldBe before
        titleNow(copy) shouldBe "Copy"
    }

    engineTest("a gesture is saved over a change of what it never read, also one another gesture on its baseline read") { book, _ ->
        val shared = authoring.read(setOf(book, copy))
        val looking = shared.reads()
        val writing = shared.reads()
        looking.titleOf(book) shouldBe "Tutorial"
        writing.titleOf(copy) shouldBe "Copy"
        rename(book, "Concurrent")

        authoring.edit(writing) { BookDraftType.draft(copy).value().setTitle("Written") }.shouldBeInstanceOf<EditOutcome.Committed<Unit>>()
        authoring.edit(looking) { BookDraftType.draft(copy).value().setTitle("Late") }.shouldBeInstanceOf<EditOutcome.Refused>()

        titleNow(copy) shouldBe "Written"
    }

    engineTest("an extension's tool reads and edits saved books through the engine that stages it") { book, _ ->
        val player = PrincipalId(PrincipalId.MINECRAFT, "steve")
        withStagedTool(checkNotNull(connections.value), "engine_one") { tool ->
            val copied = tool.copyTitle(book, copy, player)

            val commit = realm.history().first()
            copied shouldBe EditOutcome.Committed("Tutorial", commit.id.value)
            titleNow(copy) shouldBe "Tutorial"
            commit.actor.principal shouldBe SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_one")
            commit.actor.initiatedBy shouldBe SkirPrincipalId(kind = PrincipalId.MINECRAFT, id = "steve")

            tool.copyTitle(copy, book, player) { rename(copy, "Concurrent") }.shouldBeInstanceOf<EditOutcome.Refused>()
            titleNow(book) shouldBe "Tutorial"
        }
    }

    engineTest("a draft bound when a gesture started is written by its edit, and by no other") { book, _ ->
        val shared = authoring.read(setOf(book))
        val gesture = shared.reads()
        val draft = context(gesture) { BookDraftType.draft(book).value() }

        shouldThrow<IllegalArgumentException> { authoring.edit(shared.reads()) { draft.setTitle("Other") } }
        authoring.edit(gesture) { draft.setTitle("Held") }.shouldBeInstanceOf<EditOutcome.Committed<Unit>>()

        titleNow(book) shouldBe "Held"
    }

    engineTest("an edit whose reply is lost is found by its key and answers the commit it made") { book, _ ->
        val before = realm.history().size
        wire.loseReplies(COMMIT, 1)

        val outcome = retitle(authoring.read(setOf(book)), book, "Captured")

        outcome shouldBe
            EditOutcome.Committed(
                "Tutorial",
                realm
                    .history()
                    .first()
                    .id.value,
            )
        realm.history().size shouldBe before + 1
        wire.sent(COMMIT) shouldBe 1
        prepared shouldBe 1
    }

    engineTest("an edit that never arrived is sent again as it was, without running the gesture again") { book, _ ->
        val before = realm.history().size
        wire.loseRequests(COMMIT, 1)

        val outcome = retitle(authoring.read(setOf(book)), book, "Captured")

        outcome shouldBe
            EditOutcome.Committed(
                "Tutorial",
                realm
                    .history()
                    .first()
                    .id.value,
            )
        realm.history().size shouldBe before + 1
        prepared shouldBe 1
    }

    engineTest("an edit nothing answers for stays unknown until its key finds the one commit it made") { book, _ ->
        val before = realm.history().size
        val baseline = authoring.read(setOf(book))
        wire.loseReplies(COMMIT, 1)
        wire.loseReplies(LOOKUP, 1)

        val pending = retitle(baseline, book, "Captured").shouldBeInstanceOf<EditOutcome.Unknown<String>>().edit

        val made =
            realm
                .history()
                .first()
                .id.value
        pending.find() shouldBe SubmissionFate.Committed(made)
        rename(book, "Later")
        pending.resend() shouldBe EditOutcome.Committed("Tutorial", made)
        realm.history().size shouldBe before + 2
        titleNow(book) shouldBe "Later"
        prepared shouldBe 1
    }

    engineTest("deleting a page an engine read with its book clears the book's link in the same commit") { book, page ->
        val before = realm.history().size
        val baseline = authoring.read(setOf(book, page))

        val outcome = authoring.edit(baseline.reads()) { contextOf<EditContext>().delete(page.toResourceId()) }

        outcome.shouldBeInstanceOf<EditOutcome.Committed<Unit>>()
        realm.history().size shouldBe before + 1
        (page in realm.resources) shouldBe false
        context(authoring.read(setOf(book)).reads()) {
            BookDraftType
                .draft(book)
                .value()
                .pages
                .value()
                .items()
                .value() shouldBe emptyList()
        }
    }

    engineTest("deleting a page without having read its book is refused and saves nothing") { _, page ->
        val before = realm.history()
        val baseline = authoring.read(setOf(page))

        val outcome = authoring.edit(baseline.reads()) { contextOf<EditContext>().delete(page.toResourceId()) }

        outcome.shouldBeInstanceOf<EditOutcome.Refused>().problems.shouldNotBeEmpty()
        realm.history() shouldBe before
    }

    engineTest("reading a resource outside the baseline fails and names it, instead of guarding a guess") { book, page ->
        val baseline = authoring.read(setOf(page))

        shouldThrow<IllegalArgumentException> { context(baseline.reads()) { BookDraftType.draft(book) } }.message shouldContain book.value
    }

    for ((moment, during) in listOf("while its first state is on its way" to true, "while it is idle" to false)) {
        engineTest(
            "a follower whose last hint is lost $moment still reaches the saved state",
            AuthoringTimings(refresh = 200.milliseconds),
        ) { book, _ ->
            if (during) wire.afterReply(STATE) { rename(book, "Later") }

            val reached =
                reach(book, "Later") { state -> if (!during && state.titleOf(book) == "Tutorial") rename(book, "Later") }

            reached.fresh shouldBe true
        }

        engineTest("a hint $moment makes a follower read again without waiting for its interval") { book, _ ->
            val rename =
                suspend {
                    rename(book, "Later")
                    hint()
                }
            if (during) wire.afterReply(STATE, rename)

            reach(book, "Later") { state -> if (!during && state.titleOf(book) == "Tutorial") rename() }.fresh shouldBe true
        }
    }

    engineTest(
        "a followed state stops counting as fresh when the Realm does not answer, and is fresh again once it does",
        AuthoringTimings(refresh = 50.milliseconds, retry = 1.seconds),
    ) { book, _ ->
        val seen = Channel<SavedState>(Channel.UNLIMITED)
        coroutineScope {
            val following = launch { authoring.follow(setOf(book)).collect(seen::send) }
            withTimeout(10.seconds) {
                seen.receive().fresh shouldBe true
                wire.loseReplies(STATE, 1)
                val expired = seen.receive()
                expired.fresh shouldBe false
                expired.titleOf(book) shouldBe "Tutorial"
                seen.receive() shouldBe SavedState(expired.baseline, fresh = true)
            }
            following.cancel()
        }
    }

    engineTest("a read without a connection fails at once instead of waiting for one") { book, _ ->
        connections.value = null

        withTimeout(5.seconds) { shouldThrow<AuthoringUnavailable> { authoring.read(setOf(book)) } }
    }

    engineTest("readers of the same resources at the same time share one request, and one that leaves does not end it") { book, _ ->
        authoring.read(setOf(book))
        val before = wire.sent(STATE)
        val answer = CompletableDeferred<Unit>()
        wire.afterReply(STATE) { answer.await() }

        coroutineScope {
            val leaving = launch(start = CoroutineStart.UNDISPATCHED) { authoring.read(setOf(book)) }
            val staying = List(2) { async(start = CoroutineStart.UNDISPATCHED) { authoring.read(setOf(book)) } }
            leaving.cancelAndJoin()
            answer.complete(Unit)
            withTimeout(10.seconds) { staying.awaitAll().distinct() }.size shouldBe 1
        }

        wire.sent(STATE) shouldBe before + 1
        authoring.read(setOf(book))
        wire.sent(STATE) shouldBe before + 2
    }

    engineTest("a read made after an edit never joins one that started before it") { book, _ ->
        authoring.read(setOf(book))
        val answer = CompletableDeferred<Unit>()
        val grabbed = authoring.read(setOf(book))
        wire.afterReply(STATE) { answer.await() }

        coroutineScope {
            val earlier = async(start = CoroutineStart.UNDISPATCHED) { authoring.read(setOf(book)) }
            withTimeout(10.seconds) { while (wire.sent(STATE) < 3) yield() }
            retitle(grabbed, book, "Captured").shouldBeInstanceOf<EditOutcome.Committed<String>>()
            SavedState(authoring.read(setOf(book)), fresh = true).titleOf(book) shouldBe "Captured"
            answer.complete(Unit)
            earlier.await()
        }
    }

    engineTest("followers of the same resources read once per change, and only the last one to leave ends it") { book, _ ->
        val states = List(2) { Channel<SavedState>(Channel.UNLIMITED) }
        coroutineScope {
            val following = states.map { seen -> launch { authoring.follow(setOf(book)).collect(seen::send) } }
            withTimeout(10.seconds) {
                states.forEach { it.receive().titleOf(book) shouldBe "Tutorial" }
                wire.sent(STATE) shouldBe 1

                rename(book, "Second")
                hint()
                states.map { it.receive() }.map { it.titleOf(book) to it.fresh }.distinct() shouldBe listOf("Second" to true)
                wire.sent(STATE) shouldBe 2

                following.first().cancelAndJoin()
                wire.subscriptions shouldBe 1
                rename(book, "Third")
                hint()
                states.last().receive().titleOf(book) shouldBe "Third"
                wire.sent(STATE) shouldBe 3

                following.last().cancelAndJoin()
                // A hint sent now could reach the next subscription. Check that the old one closed directly.
                wire.subscriptions shouldBe 0
                rename(book, "Fourth")
                authoring.follow(setOf(book)).first().titleOf(book) shouldBe "Fourth"
                wire.sent(STATE) shouldBe 4
                wire.subscriptions shouldBe 0
            }
        }
    }

    engineTest("a change of the set a caller passed does not change what it follows") { book, page ->
        val wanted = mutableSetOf(book)
        val followed = authoring.follow(wanted)
        wanted += page
        wanted -= book

        withTimeout(10.seconds) { followed.first() }.titleOf(book) shouldBe "Tutorial"
    }

    engineTest("every follower hears that the connection is gone, and is fresh again on the next one") { book, _ ->
        val connection = connections.value
        val states = List(2) { Channel<SavedState>(Channel.UNLIMITED) }
        coroutineScope {
            val following = states.map { seen -> launch { authoring.follow(setOf(book)).collect(seen::send) } }
            withTimeout(10.seconds) {
                states.forEach { it.receive().fresh shouldBe true }
                connections.value = null
                states.forEach { it.receive().fresh shouldBe false }
                rename(book, "Later")
                connections.value = connection
                states.map { it.receive() }.map { it.titleOf(book) to it.fresh }.distinct() shouldBe listOf("Later" to true)
            }
            following.forEach { it.cancelAndJoin() }
        }
    }
}

/** An engine's client of [realm], over a [wire] that can lose messages. */
private class EngineAuthoring(
    val realm: RealmFixture,
    val authoring: RoutedAuthoring,
    val wire: UnreliableTransport,
    val connections: MutableStateFlow<AuthoringConnection?>,
    /** A second book. */
    val copy: ResourceId,
    val hint: suspend () -> Unit,
) {
    /** How often a gesture ran. */
    var prepared = 0
        private set

    /** Saves [title] as the name of [book], as an author in the panel does. */
    suspend fun rename(
        book: ResourceId,
        title: String,
    ) {
        val at = ValueLocation.of(book, ValuePath.root.field("title"))
        realm.commit(EditIntent.createSetValue(at = at, value = DataValue.StringValueWrapper(title))).shouldBeCommitted()
    }

    fun titleNow(book: ResourceId): String = realm.resources.getValue(book).text("title")

    /** Names [book] [title] and answers the name it had on [baseline]. */
    suspend fun retitle(
        baseline: EditBaseline,
        book: ResourceId,
        title: String,
        by: PrincipalId? = null,
    ): EditOutcome<String> =
        authoring.edit(baseline.reads(), initiatedBy = by) {
            prepared++
            val draft = BookDraftType.draft(book).value()
            draft.title.value().also { draft.setTitle(title) }
        }

    /** Follows [book] until it is named [title], telling [each] every state on the way. */
    suspend fun reach(
        book: ResourceId,
        title: String,
        each: suspend (SavedState) -> Unit,
    ): SavedState = withTimeout(10.seconds) { authoring.follow(setOf(book)).onEach { each(it) }.first { it.titleOf(book) == title } }
}

private fun SavedState.titleOf(book: ResourceId): String = baseline.reads().titleOf(book)

private fun EditReads.titleOf(book: ResourceId): String =
    context(this) {
        BookDraftType
            .draft(book)
            .value()
            .title
            .value()
    }

private fun <T> Availability<T>.value(): T = shouldBeInstanceOf<Availability.Available<T>>().value

/** A connection of an engine that loses the messages a test names by a part of their address. */
internal class UnreliableTransport(
    private val delegate: MessageTransport,
) : MessageTransport by delegate {
    private val lostRequests = ConcurrentHashMap<String, AtomicInteger>()
    private val lostReplies = ConcurrentHashMap<String, AtomicInteger>()
    private val afterReplies = ConcurrentHashMap<String, suspend () -> Unit>()
    private val delivered = CopyOnWriteArrayList<String>()

    private val open = ConcurrentHashMap.newKeySet<TransportSubscription>()

    val subscriptions: Int get() = open.size

    override suspend fun subscribe(
        pattern: AddressPattern,
        options: SubscriptionOptions,
    ): TransportResult<TransportSubscription> {
        val subscription =
            when (val result = delegate.subscribe(pattern, options)) {
                is TransportResult.Failure -> return result
                is TransportResult.Success -> result.value
            }
        open += subscription
        return TransportResult.Success(
            object : TransportSubscription by subscription {
                override suspend fun close() {
                    subscription.close()
                    open -= subscription
                }
            },
        )
    }

    /** Loses the next [times] requests to [address] before they reach the Realm. */
    fun loseRequests(
        address: String,
        times: Int,
    ) {
        lostRequests[address] = AtomicInteger(times)
    }

    /** Loses the Realm's reply to the next [times] requests to [address]. */
    fun loseReplies(
        address: String,
        times: Int,
    ) {
        lostReplies[address] = AtomicInteger(times)
    }

    /** Runs [action] once after the Realm answered the next request to [address] and before the engine hears it. */
    fun afterReply(
        address: String,
        action: suspend () -> Unit,
    ) {
        afterReplies[address] = action
    }

    /** How many requests to [address] reached the Realm. */
    fun sent(address: String): Int = delivered.count { address in it }

    override suspend fun request(
        message: OutboundMessage,
        timeout: Duration,
        limits: TransportLimits?,
    ): TransportResult<InboundMessage> {
        val address = message.address.value
        if (lostRequests.takes(address)) return TransportResult.Failure(TransportError.Timeout())
        delivered += address
        val reply = delegate.request(message, timeout, limits)
        afterReplies.keys
            .firstOrNull { it in address }
            ?.let(afterReplies::remove)
            ?.invoke()
        return if (lostReplies.takes(address)) TransportResult.Failure(TransportError.Timeout()) else reply
    }

    private fun Map<String, AtomicInteger>.takes(address: String): Boolean =
        entries.any { (part, left) -> part in address && left.getAndUpdate { maxOf(it - 1, 0) } > 0 }
}
