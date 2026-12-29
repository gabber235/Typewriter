package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.Mention
import com.typewritermc.identity.PROTAGONIST_TYPE_ID
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.BookContext
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.stored.Committed
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.waitingStarts
import com.typewritermc.testing.routes.FixtureBalance
import com.typewritermc.testing.routes.FixtureGiven
import com.typewritermc.testing.routes.FixtureNotice
import com.typewritermc.testing.routes.FixtureOwed
import com.typewritermc.testing.routes.fixtureBalance
import com.typewritermc.testing.routes.fixtureDraw
import com.typewritermc.testing.routes.fixtureGiven
import com.typewritermc.testing.routes.fixtureNotice
import com.typewritermc.testing.routes.fixtureOwed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldNotBeInstanceOf
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath

val StoredRuleRuntimeTest by testSuite {
    test("withdrawing a rule retires its output without needing another input write") {
        val first =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("before-withdrawal")
        val second = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore)).activate("after-withdrawal")
        first.owner.use {
            second.owner.use {
                first.lease.use { before ->
                    second.lease.use { after ->
                        val codec = StoredCodec(before.checked, before.nativeBindings)
                        val player = Protagonist(PrincipalId("minecraft", "withdrawn"))
                        val owner = codec.encode(player).ownerKey()
                        storedDatabase { store ->
                            val owners = mapOf(owner to store.admit(owner))
                            val owed = codec.wire(fixtureOwed(player).place).address()
                            StoredRuleRuntime(store, before as RealmCatalogLease).use { runtime ->
                                runtime.install("publication")
                                val initial = store.view("publication", owners)
                                initial.set(
                                    codec.wire(fixtureBalance(player).place).address(),
                                    DataValue.serializer.toJson(codec.encode(FixtureBalance(player, 10))),
                                )
                                store.commit(StoredSubmission("engine", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
                                withTimeout(5_000) { while (runtime.step()) Unit }
                                store.get(owed) shouldBe DataValue.serializer.toJson(codec.encode(FixtureOwed(player)))
                            }
                            StoredRuleRuntime(store, after as RealmCatalogLease).use { runtime ->
                                runtime.install("publication")
                                withTimeout(5_000) { while (runtime.step()) Unit }
                                store.get(owed) shouldBe null
                            }
                        }
                    }
                }
            }
        }
    }

    test("a stored entry rule observes its book condition while closed and opens after publication") {
        val active =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("book-stored-rules")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val encoder = com.typewritermc.testkit.CatalogEncoder(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "offline-book"))
                val entryId = com.typewritermc.types.ResourceId("entry")
                val pageId = com.typewritermc.types.ResourceId("page")
                val bookId = com.typewritermc.types.ResourceId("book")
                val entry =
                    com.typewritermc.testing.routes.FixtureGraphEntry(
                        com.typewritermc.types.Ref(pageId),
                        placement = com.typewritermc.authoring.GraphPlacement(),
                    )
                val page =
                    com.typewritermc.testing.routes
                        .FixtureGraphPage(com.typewritermc.types.Ref(bookId))
                val book =
                    com.typewritermc.library.Book(
                        com.typewritermc.types.Ref(com.typewritermc.types.ResourceId("library")),
                        condition =
                            com.typewritermc.formula.Var
                                .Value(false),
                    )

                fun records(open: Var<Boolean, BookContext>) =
                    mapOf(
                        skirout.kernel.v1.resource_id
                            .ResourceId(value = entryId.value) to
                            encoder.record(
                                com.typewritermc.testing.routes.FixtureGraphEntryDefinition.id
                                    .use(),
                                entry,
                            ),
                        skirout.kernel.v1.resource_id
                            .ResourceId(value = pageId.value) to
                            encoder.record(
                                com.typewritermc.testing.routes.FixtureGraphPageDefinition.id
                                    .use(),
                                page,
                            ),
                        skirout.kernel.v1.resource_id
                            .ResourceId(value = bookId.value) to
                            encoder.record(
                                com.typewritermc.library.BookDefinition.id
                                    .use(),
                                book.copy(condition = open),
                            ),
                    )
                var open: Var<Boolean, BookContext> = Var.Value(false)
                storedDatabase("closed") { store ->
                    store.admit(codec.encode(player).ownerKey())
                    StoredRuleRuntime(store, lease as RealmCatalogLease, published = { _, _ ->
                        com.typewritermc.formula.execution.ExecutionValues(
                            records(open),
                            emptyMap(),
                            lease.checked,
                            lease.nativeBindings,
                            lease.extensions.functions,
                            lease.formulaTypeNames,
                            lease.formulaExtensions,
                        )
                    }).use { runtime ->
                        val identity =
                            com.typewritermc.identity.ResourceIdentity<com.typewritermc.testing.routes.FixtureGraphEntry>(
                                entryId,
                            )
                        val output =
                            codec
                                .wire(
                                    com.typewritermc.testing.routes
                                        .fixtureEntryOwed(identity, player)
                                        .place,
                                ).address()
                        runtime.install("closed")
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        store.get(output) shouldBe null
                        open = Var.Computed(Formula("engine == engine"))
                        store.publication("engine")
                        runtime.install("engine")
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        store.get(output) shouldBe null
                        open = Var.Computed(Formula("now >= now - 1.seconds"))
                        store.publication("open")
                        runtime.install("open")
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(output)))) shouldBe
                            com.typewritermc.testing.routes
                                .FixtureEntryOwed(identity, player)
                    }
                }
            }
        }
    }

    test("a published values rule includes offline protagonists without facts and excludes session identities") {
        val active =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("values-rules")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "offline-empty"))
                val identity =
                    com.typewritermc.identity.ResourceIdentity<com.typewritermc.testing.routes.FixtureEntitlement>(
                        com.typewritermc.types.ResourceId("eligibility"),
                    )
                val resource =
                    skirout.kernel.v1.resource_id
                        .ResourceId(value = identity.resource.value)
                val encoder = com.typewritermc.testkit.CatalogEncoder(lease.checked, lease.nativeBindings)
                val record =
                    encoder.record(
                        com.typewritermc.testing.routes.FixtureEntitlementDefinition.id
                            .use(),
                        com.typewritermc.testing.routes
                            .FixtureEntitlement(true),
                    )
                var published =
                    com.typewritermc.formula.execution.ExecutionValues(
                        mapOf(resource to record),
                        emptyMap(),
                        lease.checked,
                        lease.nativeBindings,
                        lease.extensions.functions,
                        lease.formulaTypeNames,
                        lease.formulaExtensions,
                    )
                storedDatabase { store ->
                    store.admit(codec.encode(player).ownerKey())
                    val session = com.typewritermc.identity.Session(player, com.typewritermc.identity.SessionId("connection"))
                    store.admit(codec.encode(session).ownerKey())
                    StoredRuleRuntime(store, lease as RealmCatalogLease, published = { _, _ -> published }).use { runtime ->
                        runtime.install("publication")
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        val output =
                            codec
                                .wire(
                                    com.typewritermc.testing.routes
                                        .fixtureEligible(identity, player)
                                        .place,
                                ).address()
                        store.query(StoredQuery(output.declaration)).keys shouldBe setOf(output)
                        codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(output)))) shouldBe
                            com.typewritermc.testing.routes
                                .FixtureEligible(identity, player)
                        val calls =
                            com.typewritermc.testing.routes.FixtureRuleRuns
                                .calls(identity, player)
                        published =
                            com.typewritermc.formula.execution.ExecutionValues(
                                mapOf(
                                    resource to
                                        encoder.record(
                                            com.typewritermc.testing.routes.FixtureEntitlementDefinition.id
                                                .use(),
                                            com.typewritermc.testing.routes
                                                .FixtureEntitlement(true, true),
                                        ),
                                ),
                                emptyMap(),
                                lease.checked,
                                lease.nativeBindings,
                                lease.extensions.functions,
                                lease.formulaTypeNames,
                                lease.formulaExtensions,
                            )
                        store.publication("unrelated")
                        runtime.install("unrelated")
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        published =
                            com.typewritermc.formula.execution.ExecutionValues(
                                emptyMap(),
                                emptyMap(),
                                lease.checked,
                                lease.nativeBindings,
                                lease.extensions.functions,
                                lease.formulaTypeNames,
                                lease.formulaExtensions,
                            )
                        store.publication("removed")
                        runtime.install("removed")
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        store.get(output) shouldBe null
                        com.typewritermc.testing.routes.FixtureRuleRuns
                            .calls(identity, player) shouldBe calls
                    }
                }
            }
        }
    }

    test("a realm occurrence can write to a recipient outside the triggering keys using its publication") {
        val active =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("stored-recipient")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "recipient"))
                storedDatabase("notice") { store ->
                    store.admit(codec.encode(player).ownerKey())
                    val notice =
                        codec
                            .wire(
                                com.typewritermc.testing.routes
                                    .fixtureNotice()
                                    .place,
                            ).address()
                    val openings =
                        codec
                            .wire(
                                com.typewritermc.testing.routes
                                    .fixtureOpenings(player)
                                    .place,
                            ).address()
                    val published =
                        com.typewritermc.formula.execution.ExecutionValues(
                            emptyMap(),
                            emptyMap(),
                            lease.checked,
                            lease.nativeBindings,
                            lease.extensions.functions,
                            lease.formulaTypeNames,
                            lease.formulaExtensions,
                        )
                    StoredRuleRuntime(store, lease as RealmCatalogLease, published = { id, _ ->
                        id shouldBe "notice"
                        published
                    }).use { runtime ->
                        runtime.install("notice")
                        val initial = store.view("notice", emptyMap())
                        initial.set(
                            notice,
                            DataValue.serializer.toJson(
                                codec.encode(
                                    com.typewritermc.testing.routes
                                        .FixtureNotice(player),
                                ),
                            ),
                        )
                        store.commit(StoredSubmission("engine", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
                        withTimeout(5_000) { while (runtime.step()) Unit }
                        store.get(openings) shouldBe
                            DataValue.serializer.toJson(
                                codec.encode(
                                    com.typewritermc.testing.routes
                                        .FixtureOpenings(player, 1),
                                ),
                            )
                    }
                }
            }
        }
    }

    test("a row with a key of a type that is no longer installed is cleaned up like any other") {
        val active = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore)).activate("stored-unknown-key")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = codec.encode(Protagonist(PrincipalId("minecraft", "gone"))).ownerKey()
                val unknown = player.replace(PROTAGONIST_TYPE_ID, PROTAGONIST_TYPE_ID.reversed())
                shouldThrow<RuntimeException> { codec.identity(DataValue.serializer.fromJsonCode(unknown)) }
                storedDatabase { store ->
                    for (owner in listOf(player, unknown)) store.admit(owner)
                    val row =
                        codec.wire(waitingStarts().place).address().let {
                            StoredAddress(
                                it.declaration,
                                mapOf("1owner" to setOf(unknown)),
                            )
                        }
                    val view = store.view("publication", emptyMap())
                    view.set(row, DataValue.serializer.toJson(DataValue.StringValueWrapper("points to them")))
                    val pointing = mapOf(row to listOf(Mention(setOf(player), ValuePath.root, leavesNull = false)))
                    store.commit(StoredSubmission("engine", 1), view.result().copy(mentions = pointing)) shouldBe
                        StoredCommit.Decided(Committed)
                    store.purge(player, forget = true) shouldBe true
                    StoredRuleRuntime(store, lease as RealmCatalogLease).use { runtime ->
                        withTimeout(5_000) { while (runtime.step()) Unit }
                    }
                    store.count(row.declaration) shouldBe 0
                }
            }
        }
    }

    test("work of a Kotlin handler that keeps failing keeps nothing of what ended, since it never asks for that") {
        val active =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("stored-failing")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = codec.encode(Protagonist(PrincipalId("minecraft", "recipient"))).ownerKey()
                val notice = codec.encode(FixtureNotice(Protagonist(PrincipalId("minecraft", "unknown"))))
                val unreadable = DataValue.serializer.toJsonCode(notice).replace(PROTAGONIST_TYPE_ID, PROTAGONIST_TYPE_ID.reversed())
                storedDatabase("notice") { store ->
                    StoredRuleRuntime(store, lease as RealmCatalogLease).use { runtime ->
                        runtime.install("notice")

                        suspend fun failing() =
                            shouldThrow<RuntimeException> { withTimeout(5_000) { while (runtime.step()) Unit } }
                                .shouldNotBeInstanceOf<TimeoutCancellationException>()
                        val view = store.view("notice", emptyMap())
                        view.set(codec.wire(fixtureNotice().place).address(), Json.parseToJsonElement(unreadable))
                        store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
                        failing()
                        store.admit(player)
                        store.purge(player, forget = true) shouldBe true
                        store.invalidations(10).forEach { store.acknowledge(it.id) }

                        store.outdated() shouldBe null
                        store.work(10).shouldNotBeEmpty()
                        store.view("notice", emptyMap()).endedSince(0, setOf(player)) shouldBe emptySet()
                        failing()
                    }
                }
            }
        }
    }

    test("a handler the realm runs rolls from its stored work, so the same event rolls the same and the next one rolls anew") {
        val active =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("stored-draw")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "recipient"))
                val notice = codec.wire(fixtureNotice().place).address()
                val draw = codec.wire(fixtureDraw(player).place).address()

                suspend fun twoDraws(): List<Any?> {
                    val drawn = mutableListOf<Any?>()
                    storedDatabase("notice") { store ->
                        store.admit(codec.encode(player).ownerKey())
                        StoredRuleRuntime(store, lease as RealmCatalogLease).use { runtime ->
                            runtime.install("notice")
                            var sequence = 0L

                            suspend fun write(value: FixtureNotice?) {
                                val view = store.view("notice", emptyMap())
                                view.set(notice, value?.let { DataValue.serializer.toJson(codec.encode(it)) })
                                store.commit(StoredSubmission("engine", ++sequence), view.result()) shouldBe StoredCommit.Decided(Committed)
                                withTimeout(5_000) { while (runtime.step()) Unit }
                            }
                            repeat(2) {
                                write(FixtureNotice(player))
                                drawn += checkNotNull(store.get(draw)).toString()
                                write(null)
                            }
                        }
                    }
                    return drawn
                }
                val first = twoDraws()
                first.distinct().size shouldBe 2
                twoDraws() shouldBe first
            }
        }
    }

    test("a discovered stored rule maintains an offline reward and retires it when fulfilled or its receiver disappears") {
        val active =
            RealmCatalog(
                artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class)),
            ).activate("stored-rules")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "offline"))
                val owner = codec.encode(player).ownerKey()
                storedDatabase { store ->
                    val owners = mapOf(owner to store.admit(owner))
                    val balance = codec.wire(fixtureBalance(player).place).address()
                    val given = codec.wire(fixtureGiven(player).place).address()
                    val owed = codec.wire(fixtureOwed(player).place).address()
                    StoredRuleRuntime(store, lease as RealmCatalogLease).use { runtime ->
                        runtime.install("publication") shouldBe true
                        shouldThrow<StoredPending> { store.get(owed) }

                        suspend fun drain() = withTimeout(5_000) { while (runtime.step()) Unit }
                        drain()
                        val initial = store.view("publication", owners)
                        initial.set(balance, DataValue.serializer.toJson(codec.encode(FixtureBalance(player, 10))))
                        store.commit(StoredSubmission("engine", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
                        shouldThrow<StoredPending> { store.get(owed) }
                        drain()
                        codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(owed)))) shouldBe FixtureOwed(player)
                        val openings =
                            codec
                                .wire(
                                    com.typewritermc.testing.routes
                                        .fixtureOpenings(player)
                                        .place,
                                ).address()
                        codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(openings)))) shouldBe
                            com.typewritermc.testing.routes
                                .FixtureOpenings(player, 1)
                        val claim = store.view("publication", owners)
                        claim.set(given, DataValue.serializer.toJson(codec.encode(FixtureGiven(player))))
                        store.commit(StoredSubmission("engine", 2), claim.result()) shouldBe StoredCommit.Decided(Committed)
                        drain()
                        store.get(owed) shouldBe null
                        val clear = store.view("publication", owners)
                        clear.set(given, null)
                        store.commit(StoredSubmission("engine", 3), clear.result()) shouldBe StoredCommit.Decided(Committed)
                        drain()
                        codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(owed)))) shouldBe FixtureOwed(player)
                        val retire = store.view("publication", owners)
                        retire.set(balance, null)
                        store.commit(StoredSubmission("engine", 4), retire.result()) shouldBe StoredCommit.Decided(Committed)
                        drain()
                        store.get(owed) shouldBe null
                    }
                }
            }
        }
    }
}
