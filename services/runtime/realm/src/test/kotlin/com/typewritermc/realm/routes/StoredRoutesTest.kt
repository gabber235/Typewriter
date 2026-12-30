package com.typewritermc.realm.routes

import com.surrealdb.Surreal
import com.typewritermc.engine.stored.NatsStoredTransport
import com.typewritermc.engine.stored.PlaytestContent
import com.typewritermc.engine.stored.SelectPlaytestContent
import com.typewritermc.engine.stored.StoredDemand
import com.typewritermc.engine.stored.SubmissionId
import com.typewritermc.engine.stored.playtestContent
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.realm.session.EngineOwners
import com.typewritermc.realm.session.SessionAdmissions
import com.typewritermc.realm.storage.StoredAddress
import com.typewritermc.realm.storage.StoredCommit
import com.typewritermc.realm.storage.StoredDependent
import com.typewritermc.realm.storage.StoredEvent
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.realm.storage.address
import com.typewritermc.realm.storage.execute
import com.typewritermc.realm.storage.openTestDatabase
import com.typewritermc.realm.storage.ownerKey
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.NatsTestServer
import com.typewritermc.services.libs.communicator.testing.onBroker
import com.typewritermc.services.libs.filetransfer.blob.InMemoryBlobEndpoint
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import skirout.editor.v1.stored.KeptCall
import skirout.editor.v1.stored.PurgeKind
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.stored.WhenRefused
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.typed_value.PortableValue
import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.UUID
import kotlin.time.Duration.Companion.seconds
import com.typewritermc.realm.storage.StoredSubmission as RealmSubmission

val StoredRoutesTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a renewed follower survives while an abandoned engine expires") {
        val time = kotlin.time.TestTimeSource()
        val followers = StoredFollowers<String>(time)
        followers.install("left", "abandoned")
        followers.install("right", "first")
        time += 20.seconds
        followers.install("right", "renewed")
        time += 40.seconds
        followers.active() shouldBe listOf("renewed")
    }

    val broker = testFixture { NatsTestServer.start() }
    test("a second engine receives the first engine's committed row over the broker") {
        onBroker(broker().url) {
            val telemetry = TelemetryTestHarness.create()

            // A service hears replies only on the inbox of its own name, and the realm answers no other.
            suspend fun client(service: String) =
                Communicator(transport("_INBOX.$service."), telemetry.telemetry, ContextPropagators.noop())
            val address = RealmRouteScope("organization", "realm")
            val realm = client("realm_host")

            suspend fun connected(
                service: String,
                engine: String,
            ) = NatsStoredTransport(client(service), RealmServiceRouteScope(address.organizationId, address.realmId, service), engine)
            val sender = connected("writer_host", "writer")
            val observer = connected("reader_host", "reader")
            val impostor = connected("reader_host", "writer")
            val catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore)).activate("stored")
            val codec = StoredCodec(catalog.lease.checked, catalog.lease.nativeBindings)
            val player = Protagonist(PrincipalId("minecraft", "player"))
            val owner = codec.encode(player)
            val place = codec.wire(playtestContent(player).place)
            val database = Surreal()
            database.openTestDatabase("routes")
            database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
            val store = StoredRepository(database)
            store.publication("published")
            val admissions = SessionAdmissions(store) { codec.encode(it).ownerKey() }
            val connection = java.time.Instant.EPOCH

            fun held(time: java.time.Instant) =
                skirout.service.v1.session.SessionEntry.serializer
                    .toBytes(
                        skirout.service.v1.session.SessionEntry(
                            protagonist =
                                skirout.service.v1.session.Protagonist(
                                    principal =
                                        skirout.kernel.v1.principal_id
                                            .PrincipalId(kind = "minecraft", id = "player"),
                                ),
                            since = connection,
                            state =
                                skirout.service.v1.session.SessionState.HeldWrapper(
                                    skirout.service.v1.session.SessionHold(
                                        holder =
                                            skirout.kernel.v1.session_id
                                                .EngineId(value = "writer"),
                                        connected = time,
                                        activation = "run",
                                        claim = "claim",
                                    ),
                                ),
                        ),
                    ).toByteArray()
            val key = "minecraft.player.session"
            admissions.accept(key, held(connection))
            val session = com.typewritermc.identity.Session(player, com.typewritermc.identity.SessionId("session"))
            val engine = com.typewritermc.identity.Engine(com.typewritermc.identity.EngineId("writer"))
            val sessionOwner = codec.encode(session).ownerKey()
            checkNotNull(store.lifetime(sessionOwner))
            // Only the topology admits an engine, so a session record left behind brings back none.
            store.lifetime(codec.encode(engine).ownerKey()) shouldBe null
            val initial = checkNotNull(store.lifetime(owner.ownerKey()))
            store.purge(owner.ownerKey(), true, initial) shouldBe true
            SessionAdmissions(store) { codec.encode(it).ownerKey() }.accept(key, held(connection))
            store.lifetime(owner.ownerKey()) shouldBe null
            store.lifetime(sessionOwner) shouldBe null
            admissions.accept(key, held(connection.plusSeconds(1)))
            val token = checkNotNull(store.lifetime(owner.ownerKey()))
            checkNotNull(store.lifetime(sessionOwner))
            admissions.expire(key)
            store.lifetime(sessionOwner) shouldBe null
            store.lifetime(owner.ownerKey()) shouldBe token
            val attempts = mutableListOf<WriteRun>()
            var competing: (suspend () -> Unit)? = null
            var keeping = emptyMap<String, PortableValue>()
            val owners =
                EngineOwners({ mapOf("writer" to "writer_host", "reader" to "reader_host") }) { codec.encode(it).ownerKey() }
            val storage = InMemoryBlobEndpoint()
            val routes =
                StoredRoutes(store, address, realm, this, owners, storage, { read -> read(codec, null) }, secondPerRead()) { call, run, _ ->
                    attempts += run
                    execute(codec, call, run)
                    kept = keeping
                    competing?.let { write ->
                        competing = null
                        write()
                    }
                }
            val router = realm.createRouter(communicatorRoutes { routes.register(this) }, this)
            try {
                router.start() shouldBe RouterResult.Success
                val request =
                    StoredSubmission(
                        engine = "",
                        epoch = "",
                        sequence = 0L,
                        lifetimes = listOf(StoredLifetime(owner = owner, token = token)),
                        call = SubmittedCall.SentWrapper(codec.encode(SelectPlaytestContent(player, "book"))),
                        run = "book",
                        seen = 0L,
                    )
                impostor.commit(SubmissionId(UUID.randomUUID(), 1), StoredSubmission.serializer.toBytes(request).toByteArray()) shouldBe
                    Refused(FOREIGN_ENGINE)
                attempts.size shouldBe 0
                var sent = false
                val result =
                    withTimeout(15.seconds) {
                        observer
                            .follow(UUID.randomUUID(), MutableStateFlow(StoredDemand(setOf(place))))
                            .map { it.view }
                            .onEach { state ->
                                if (state.ready && !sent) {
                                    sent = true
                                    sender.commit(
                                        SubmissionId(UUID.randomUUID(), 1),
                                        StoredSubmission.serializer.toBytes(request).toByteArray(),
                                    ) shouldBe
                                        Committed
                                }
                            }.first { it.ready && place in it.values }
                    }
                codec.record(result.values.getValue(place)) shouldBe PlaytestContent(player, "book")
                sender.purge(StoredLifetime(owner = owner, token = token), PurgeKind.ResetWrapper(WhenRefused.BLOCK)) shouldBe Committed
                sender.purge(StoredLifetime(owner = owner, token = token), PurgeKind.ResetWrapper(WhenRefused.BLOCK)) shouldBe
                    Refused("The stored owner lifetime changed")
                val reset =
                    withTimeout(15.seconds) {
                        observer
                            .follow(UUID.randomUUID(), MutableStateFlow(StoredDemand(setOf(place), setOf(owner))))
                            .map { it.view }
                            .first { it.ready && place !in it.values && it.lifetimes[owner] != token }
                    }
                val fresh = checkNotNull(reset.lifetimes[owner])

                // Another engine's write lands between the read and the commit, so the attempt runs again at a later time.
                val late =
                    StoredSubmission.serializer
                        .toBytes(
                            StoredSubmission(
                                engine = "",
                                epoch = "",
                                sequence = 0L,
                                lifetimes = listOf(StoredLifetime(owner = owner, token = fresh)),
                                call = SubmittedCall.SentWrapper(codec.encode(SelectPlaytestContent(player, "late"))),
                                run = "late",
                                seen = 0L,
                            ),
                        ).toByteArray()
                val id = SubmissionId(UUID.randomUUID(), 1)
                attempts.clear()
                competing = {
                    val other = store.view("published", mapOf(owner.ownerKey() to fresh))
                    other.set(place.address(), DataValue.serializer.toJson(codec.encode(PlaytestContent(player, "other"))))
                    store.commit(RealmSubmission("other", 1), other.result()) shouldBe StoredCommit.Decided(Committed)
                }
                sender.commit(id, late) shouldBe Committed
                attempts.zipWithNext { first, second -> second.now > first.now } shouldBe listOf(true)
                // Both attempts roll what the engine predicted.
                attempts.map { it.id } shouldBe listOf("late", "late")
                // A decided write that is sent again keeps its decision and never reads the clock.
                sender.commit(id, late) shouldBe Committed
                attempts.size shouldBe 2

                // What changes keep comes back with the decision, and is the same when they are sent again.
                val gained =
                    Kept(
                        mapOf("gained" to PortableValue(actualType = ScalarKind.TEXT.use, payload = DataValue.StringValueWrapper("gold"))),
                    )
                val gaining = SubmissionId(UUID.randomUUID(), 1)
                keeping = gained.values
                sender.commit(gaining, late) shouldBe gained
                keeping = emptyMap()
                sender.commit(gaining, late) shouldBe gained

                // A call kept in the storage is decided like any other, and its decision outlives what was kept.
                val bytes = DataValue.serializer.toBytes(codec.encode(SelectPlaytestContent(player, "kept"))).toByteArray()
                val kept = storage.put(bytes)
                val large =
                    StoredSubmission.serializer
                        .toBytes(
                            request.copy(
                                lifetimes = listOf(StoredLifetime(owner = owner, token = fresh)),
                                call = SubmittedCall.KeptWrapper(KeptCall(digest = kept.digest.value, size = kept.size)),
                            ),
                        ).toByteArray()
                val keptId = SubmissionId(UUID.randomUUID(), 1)

                fun content() = store.get(place.address())?.let { codec.record(DataValue.serializer.fromJson(it)) }
                sender.commit(keptId, large) shouldBe Committed
                content() shouldBe PlaytestContent(player, "kept")
                storage.remove(kept.digest)
                sender.commit(keptId, large) shouldBe Committed
                // Without it nothing is decided but the refusal, and what was stored stays whole.
                sender.commit(SubmissionId(UUID.randomUUID(), 1), large) shouldBe Refused(REPORT_GONE)
                content() shouldBe PlaytestContent(player, "kept")

                // What came of an occurrence reaches every engine that holds the player it is about, with its reason.
                val following = listOf(observer, sender).map { CompletableDeferred<Unit>() to it }
                val told =
                    following.map { (ready, engine) ->
                        async {
                            engine
                                .follow(UUID.randomUUID(), MutableStateFlow(StoredDemand(owners = setOf(owner))))
                                .onEach { if (it.view.ready) ready.complete(Unit) }
                                .first { it.outcomes.isNotEmpty() }
                                .outcomes
                                .map { listOf(it.entry.value, it.owner, it.refused) }
                        }
                    }
                withTimeout(15.seconds) {
                    following.forEach { it.first.await() }
                    store.refuseOccurrence("event", owner.ownerKey(), fresh, "The wall is full")
                    told.awaitAll() shouldBe List(2) { listOf(listOf("event", owner, "The wall is full")) }
                }
            } finally {
                router.stop()
                routes.close()
                database.close()
                catalog.lease.close()
                catalog.owner?.close()
                telemetry.close()
            }
        }
    }
}

/** Something of [owner] changes in their [lifetime], and what the entry [entry] would do about it is refused for [reason]. */
private fun StoredRepository.refuseOccurrence(
    entry: String,
    owner: String,
    lifetime: String,
    reason: String,
) {
    val lifetimes = mapOf(owner to lifetime)
    val source = StoredAddress("kept", mapOf("owner" to setOf(owner)))
    val change = view("published", lifetimes)
    change.set(source, JsonPrimitive(1))
    commit(RealmSubmission("other", 2), change.result()) shouldBe StoredCommit.Decided(Committed)
    val event = invalidations(100).last()
    val occurrence = StoredDependent(entry, lifetimes, after = mapOf(source to JsonPrimitive(1)))
    advanceInvalidation(event, dependencyPage(event, 10), listOf(occurrence)) shouldBe true
    val refused = view("published", lifetimes)
    refused.follow(StoredEvent.ForPlayer(ResourceIdentity<Resource>(ResourceId(entry)), owner))
    refused.require(false, reason)
    complete(work(100).single { it.key == entry }, refused.result()) shouldBe true
}

/** A clock that is a second later each time it is read. */
private fun secondPerRead() =
    object : Clock() {
        private var now = Instant.EPOCH

        override fun instant(): Instant = now.also { now = it.plusSeconds(1) }

        override fun getZone() = ZoneOffset.UTC

        override fun withZone(zone: ZoneId) = this
    }
