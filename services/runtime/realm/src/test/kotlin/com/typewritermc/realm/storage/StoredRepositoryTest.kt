package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import com.typewritermc.realm.SURREALDB_EMBEDDED_VERSION
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.mainSpanBlocking
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonPrimitive
import java.nio.file.Files

val StoredRepositoryTest by testSuite {
    test("two spends validate the whole read set before deciding") {
        storedDatabase { store ->
            val lifetime = store.admit("player")
            val owners = mapOf("player" to lifetime)
            val coins = StoredAddress("coins", mapOf("owner" to setOf("player")))
            val initial = store.view("publication", owners)
            initial.set(coins, JsonPrimitive(10))
            store.commit(StoredSubmission("initial", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
            val a = store.view("publication", owners)
            val b = store.view("publication", owners)
            a.get(coins) shouldBe JsonPrimitive(10)
            b.get(coins) shouldBe JsonPrimitive(10)
            a.set(coins, JsonPrimitive(2))
            b.set(coins, JsonPrimitive(3))
            store.commit(StoredSubmission("a", 1), a.result()) shouldBe StoredCommit.Decided(Committed)
            store.commit(StoredSubmission("b", 1), b.result()) shouldBe StoredCommit.Retry
            val retry = store.view("publication", owners)
            retry.require(retry.get(coins) == JsonPrimitive(10), "Not enough coins")
            store.commit(StoredSubmission("b", 1), retry.result()) shouldBe StoredCommit.Decided(Refused("Not enough coins"))
            store.view("publication", owners).get(coins) shouldBe JsonPrimitive(2)
        }
    }

    test("an unrelated write completes while another evaluation is suspended") {
        storedDatabase { store ->
            coroutineScope {
                val entered = CompletableDeferred<Unit>()
                val resume = CompletableDeferred<Unit>()
                val writer = StoredWriter(store)
                val slow =
                    async(Dispatchers.Default) {
                        writer.submit(StoredSubmission("slow", 1), "publication", emptyMap()) {
                            entered.complete(Unit)
                            resume.await()
                            set(StoredAddress("slow"), JsonPrimitive(1))
                        }
                    }
                entered.await()
                withTimeout(5_000) {
                    writer.submit(StoredSubmission("fast", 1), "publication", emptyMap()) {
                        set(StoredAddress("fast"), JsonPrimitive(2))
                    } shouldBe Committed
                }
                resume.complete(Unit)
                slow.await() shouldBe Committed
            }
        }
    }

    test("contending submissions retry in chains while unrelated work stays independent") {
        storedDatabase { store ->
            coroutineScope {
                val coins = StoredAddress("coins")
                val evaluations = java.util.concurrent.atomic.AtomicInteger()
                val started = CompletableDeferred<Unit>()
                val count = 12
                val writer = StoredWriter(store)
                val jobs = List(count) { index ->
                    async {
                        writer.submit(StoredSubmission("engine$index", 1), "publication", emptyMap()) {
                            val before = get(coins)?.jsonPrimitive?.content?.toInt() ?: 0
                            if (evaluations.incrementAndGet() == count) started.complete(Unit)
                            started.await()
                            kotlinx.coroutines.yield()
                            set(coins, JsonPrimitive(before + 1))
                        }
                    }
                }
                jobs.forEach { it.await() shouldBe Committed }
                store.get(coins) shouldBe JsonPrimitive(count)
                check(evaluations.get() <= 2 * count) { "Evaluated ${evaluations.get()} proposals for $count submissions" }
            }
        }
    }

    test("a hot chain uses preceding proposals without repeating evaluation") {
        storedDatabase { store ->
            val coins = StoredAddress("coins")
            var evaluations = 0
            val operations =
                (1L..8L).map { sequence ->
                    StoredOperation(StoredSubmission("engine", sequence), emptyMap()) {
                        evaluations++
                        val previous = get(coins)?.jsonPrimitive?.content?.toInt() ?: 0
                        set(coins, JsonPrimitive(previous + 1))
                    }
                }
            StoredWriter(store).submitBatch(operations, maxChain = 4) shouldBe List(8) { Committed }
            store.view("publication", emptyMap()).get(coins) shouldBe JsonPrimitive(8)
            evaluations shouldBe 8
        }
    }

    test("a conflicting hot chain discards all uncommitted descendants") {
        storedDatabase { store ->
            coroutineScope {
                val entered = CompletableDeferred<Unit>()
                val resume = CompletableDeferred<Unit>()
                val coins = StoredAddress("coins")
                var evaluations = 0
                var interrupted = false
                val operations =
                    (1L..3L).map { sequence ->
                        StoredOperation(StoredSubmission("engine", sequence), emptyMap()) {
                            evaluations++
                            val previous = get(coins)?.jsonPrimitive?.content?.toInt() ?: 0
                            set(coins, JsonPrimitive(previous + 1))
                            if (sequence == 3L && !interrupted) {
                                interrupted = true
                                entered.complete(Unit)
                                resume.await()
                            }
                        }
                    }
                val result = async(Dispatchers.Default) { StoredWriter(store).submitBatch(operations) }
                entered.await()
                val competitor = store.view("publication", emptyMap())
                competitor.set(coins, JsonPrimitive(10))
                store.commit(StoredSubmission("other", 1), competitor.result()) shouldBe StoredCommit.Decided(Committed)
                resume.complete(Unit)
                result.await() shouldBe List(3) { Committed }
                store.view("publication", emptyMap()).get(coins) shouldBe JsonPrimitive(13)
                evaluations shouldBe 6
            }
        }
    }

    test("membership and absence prevent a stale claim and a stale refusal") {
        storedDatabase { store ->
            val query = StoredQuery("claim")
            val first = store.view("publication", emptyMap())
            first.query(query) shouldBe emptyMap()
            val other = store.view("publication", emptyMap())
            other.set(StoredAddress("claim"), JsonPrimitive(true))
            store.commit(StoredSubmission("a", 1), other.result()) shouldBe StoredCommit.Decided(Committed)
            first.require(false, "No claims")
            store.commit(StoredSubmission("b", 1), first.result()) shouldBe StoredCommit.Retry
        }
    }

    test("a publication change invalidates both accepted and refused evaluations") {
        storedDatabase { store ->
            val accepted = store.view("publication", emptyMap())
            accepted.set(StoredAddress("coins"), JsonPrimitive(1))
            val refused = store.view("publication", emptyMap())
            refused.require(false, "Old requirement")
            store.publication("replacement")
            store.commit(StoredSubmission("a", 1), accepted.result()) shouldBe StoredCommit.Retry
            store.commit(StoredSubmission("b", 1), refused.result()) shouldBe StoredCommit.Retry
        }
    }

    test("engine decisions cannot advance past a missing submission") {
        storedDatabase { store ->
            val first = store.view("publication", emptyMap())
            first.set(StoredAddress("coins"), JsonPrimitive(1))
            store.commit(StoredSubmission("engine", 2), first.result()) shouldBe StoredCommit.OutOfOrder
            store.prefix("engine") shouldBe 0L
            store.commit(StoredSubmission("engine", 1), first.result()) shouldBe StoredCommit.Decided(Committed)
            store.prefix("engine") shouldBe 1L
        }
    }

    test("a follow snapshot includes one coherent state and never admits an unknown owner") {
        storedDatabase { store ->
            val lifetime = store.admit("player")
            val address = StoredAddress("coins", mapOf("owner" to setOf("player")))
            val view = store.view("publication", mapOf("player" to lifetime))
            view.set(address, JsonPrimitive(7))
            store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
            val snapshot = store.follow("engine", listOf(StoredQuery("coins")), setOf("player", "unknown"))
            snapshot.rows[address] shouldBe JsonPrimitive(7)
            snapshot.prefix shouldBe 1L
            snapshot.lifetimes shouldBe mapOf("player" to lifetime)
            store.lifetime("unknown") shouldBe null
            store.population() shouldBe setOf("player")
            store.purge("player", forget = true, expectedLifetime = "stale") shouldBe false
            store.lifetime("player") shouldBe lifetime
            store.purge("player", forget = true, expectedLifetime = lifetime) shouldBe true
        }
    }

    test("a duplicate returns its historical decision after reset and forget") {
        storedDatabase { store ->
            val owner = "player"
            val lifetime = store.admit(owner)
            val address = StoredAddress("coins", mapOf("owner" to setOf(owner)))
            val pending = store.view("publication", mapOf(owner to lifetime))
            pending.set(address, JsonPrimitive(12))
            store.commit(StoredSubmission("engine", 1), pending.result()) shouldBe StoredCommit.Decided(Committed)
            val stale = store.view("publication", mapOf(owner to lifetime))
            stale.set(address, JsonPrimitive(99))
            store.purge(owner, forget = false)
            store.invalidations(10).first { address in it.changes }.lifetimes[owner] shouldBe lifetime
            store.population() shouldBe setOf(owner)
            store.commit(StoredSubmission("engine", 2), stale.result()) shouldBe StoredCommit.Decided(Refused("Owner lifetime ended"))
            store.commit(StoredSubmission("engine", 1), pending.result()) shouldBe StoredCommit.Decided(Committed)
            store.view("publication", mapOf(owner to store.admit(owner))).get(address) shouldBe null
            store.purge(owner, forget = true)
            store.population() shouldBe emptySet()
            (store.admit(owner) == lifetime) shouldBe false
        }
    }

    test("an owned read cannot cross a reset even when the value becomes equal again") {
        storedDatabase { store ->
            val lifetime = store.admit("player")
            val address = StoredAddress("coins", mapOf("owner" to setOf("player")))
            val seed = store.view("publication", mapOf("player" to lifetime))
            seed.set(address, JsonPrimitive(1))
            store.commit(StoredSubmission("seed", 1), seed.result()) shouldBe StoredCommit.Decided(Committed)
            val old = store.view("publication", emptyMap())
            old.get(address) shouldBe JsonPrimitive(1)
            old.set(StoredAddress("global"), JsonPrimitive(true))
            store.purge("player", forget = false)
            val replacement = store.view("publication", mapOf("player" to store.admit("player")))
            replacement.set(address, JsonPrimitive(1))
            store.commit(StoredSubmission("replacement", 1), replacement.result()) shouldBe StoredCommit.Decided(Committed)
            store.commit(StoredSubmission("old", 1), old.result()) shouldBe StoredCommit.Decided(Refused("Owner lifetime ended"))
            store.view("publication", emptyMap()).get(StoredAddress("global")) shouldBe null
        }
    }

    test("an older derived run cannot clear a later invalidation") {
        storedDatabase { store ->
            val address = StoredAddress("coins")
            val view = store.view("publication", emptyMap())
            view.set(address, JsonPrimitive(4))
            store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
            store.invalidations(10).single().changes[address] shouldBe JsonPrimitive(4)
            val invalidation = store.invalidations(10).single()
            store.schedule(invalidation.id, "reward", emptyMap()) shouldBe true
            val old = store.work(10).single()
            val next = store.view("publication", emptyMap())
            next.set(address, JsonPrimitive(5))
            store.commit(StoredSubmission("engine", 2), next.result()) shouldBe StoredCommit.Decided(Committed)
            val second = store.invalidations(10).first { it.id != invalidation.id }
            store.schedule(second.id, "reward", emptyMap()) shouldBe true
            store.complete(old, store.view("publication", emptyMap()).result()) shouldBe false
            val current = store.work(10).single()
            current.before shouldBe mapOf(address to null)
            store.acknowledge(invalidation.id)
            store.acknowledge(second.id)
            store.work(10).single().before shouldBe mapOf(address to null)
            store.complete(current, store.view("publication", emptyMap()).result()) shouldBe true
            store.work(10) shouldBe emptyList()
        }
    }

    test("a snapshot marks a maintained answer pending before its invalidation is scheduled") {
        storedDatabase { store ->
            val source = StoredAddress("source")
            val output = StoredAddress("output")
            val seed = store.view("publication", emptyMap())
            seed.set(source, JsonPrimitive(1))
            store.commit(StoredSubmission("engine", 1), seed.result()) shouldBe StoredCommit.Decided(Committed)
            store.schedule(store.invalidations(10).single().id, "derived", emptyMap()) shouldBe true
            val work = store.work(10).single()
            val answer = store.view("publication", emptyMap())
            answer.produce("derived", output, answer.get(source))
            store.complete(work, answer.result()) shouldBe true
            store.follow("engine", listOf(StoredQuery("output")), emptySet()).pending shouldBe emptySet()
            val change = store.view("publication", emptyMap())
            change.set(source, JsonPrimitive(2))
            store.commit(StoredSubmission("engine", 2), change.result()) shouldBe StoredCommit.Decided(Committed)
            store.follow("engine", listOf(StoredQuery("output")), emptySet()).pending shouldBe setOf(output)
        }
    }

    test("a refused occurrence completes once and later input changes cannot replay it") {
        storedDatabase { store ->
            val source = StoredAddress("source")
            val gate = StoredAddress("gate")
            val initial = store.view("publication", emptyMap())
            initial.set(source, JsonPrimitive(1))
            initial.set(gate, JsonPrimitive(false))
            store.commit(StoredSubmission("engine", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
            val event = store.invalidations(10).single()
            val occurrence = StoredDependent("handler", emptyMap(), after = mapOf(source to JsonPrimitive(1)))
            store.advanceInvalidation(event, store.dependencyPage(event, 10), listOf(occurrence)) shouldBe true
            val work = store.work(10).single()
            val refused = store.view("publication", emptyMap())
            refused.require(refused.get(gate) == JsonPrimitive(true), "Not ready")
            store.complete(work, refused.result()) shouldBe true
            store.complete(work, refused.result()) shouldBe false
            val change = store.view("publication", emptyMap())
            change.set(gate, JsonPrimitive(true))
            store.commit(StoredSubmission("engine", 2), change.result()) shouldBe StoredCommit.Decided(Committed)
            val update = store.invalidations(10).single()
            store.dependencyPage(update, 10).bindings shouldBe emptyList()
            store.work(10) shouldBe emptyList()
        }
    }

    test("resumable maintenance covers offline identities and insertions behind the scan cursor") {
        storedDatabase { store ->
            store.admit("b")
            store.admit("d")
            store.startScan("reward")
            val maintenance =
                StoredMaintenance(
                    store,
                    bindings = { _, owners ->
                        owners.mapNotNull { owner ->
                            store.lifetime(owner)?.let {
                                StoredDependent(
                                    "reward:$owner",
                                    mapOf(owner to it),
                                )
                            }
                        }
                    },
                    evaluate = { key, view ->
                        val owner = key.key.substringAfter(':')
                        val coins = StoredAddress("coins", mapOf("owner" to setOf(owner)))
                        val owed = StoredAddress("owed", mapOf("owner" to setOf(owner)))
                        view.set(owed, JsonPrimitive(view.get(coins) == null))
                    },
                    pageSize = 1,
                )
            maintenance.step() shouldBe true
            store.scans(10).single().cursor shouldBe "b"
            store.admit("a")
            withTimeout(5_000) { while (maintenance.step()) Unit }
            store
                .query(StoredQuery("owed"))
                .keys
                .flatMap { it.owners }
                .toSet() shouldBe setOf("a", "b", "d")
            store.scans(10) shouldBe emptyList()
            store.purge("b", forget = false)
            withTimeout(5_000) { while (maintenance.step()) Unit }
            store
                .query(StoredQuery("owed"))
                .keys
                .flatMap { it.owners }
                .toSet() shouldBe setOf("a", "b", "d")
            store.purge("d", forget = true)
            withTimeout(5_000) { while (maintenance.step()) Unit }
            store
                .query(StoredQuery("owed"))
                .keys
                .flatMap { it.owners }
                .toSet() shouldBe setOf("a", "b")
        }
    }

    test("a lost decision and derived work survive closing and reopening SurrealKV") {
        val directory = Files.createTempDirectory("stored_reopen")
        val telemetry = TelemetryTestHarness.create()
        val provider =
            DatabaseProvider(
                RealmDatabaseConfiguration(
                    endpoint = DatabaseEndpoint.Embedded.SurrealKv(directory),
                    authentication = DatabaseAuthentication.None,
                    namespace = "stored",
                    database = "reopen",
                    expectedVersion = SURREALDB_EMBEDDED_VERSION,
                ),
            )

        fun open() =
            telemetry.telemetry.mainSpanBlocking(
                name = "test.stored.reopen",
                unhandledFailureSlug = ErrorSlug.of("test-stored-reopen-failed"),
            ) {
                provider.connect()
            }
        val address = StoredAddress("coins")
        val submission = StoredSubmission("engine", 1)
        try {
            open().use { database ->
                val store = StoredRepository(database)
                store.publication("publication")
                val view = store.view("publication", emptyMap())
                view.set(address, JsonPrimitive(4))
                store.commit(submission, view.result()) shouldBe StoredCommit.Decided(Committed)
                store.schedule(store.invalidations(10).single().id, "owed", emptyMap()) shouldBe true
                val scan = store.startScan("offline")
                store.advanceScan(scan, "player", emptyList(), finished = false) shouldBe true
            }
            open().use { database ->
                val store = StoredRepository(database)
                store.decision(submission) shouldBe Committed
                store.view("publication", emptyMap()).get(address) shouldBe JsonPrimitive(4)
                store.work(10).single().key shouldBe "owed"
                store.prefix("engine") shouldBe 1L
                store.scans(10).single().cursor shouldBe "player"
            }
        } finally {
            telemetry.close()
            directory.toFile().deleteRecursively()
        }
    }
}

private suspend fun storedDatabase(body: suspend (StoredRepository) -> Unit) {
    Surreal().use { database ->
        database.openTestDatabase("stored")
        database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
        val store = StoredRepository(database)
        store.publication("publication")
        body(store)
    }
}
