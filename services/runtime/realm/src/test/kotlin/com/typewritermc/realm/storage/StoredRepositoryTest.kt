package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.events.RuleUse
import com.typewritermc.formula.execution.Mention
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.SURREALDB_EMBEDDED_VERSION
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.mainSpanBlocking
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Instant

val StoredRepositoryTest by testSuite {
    test("an explicit write cannot overwrite or remove a maintained answer even when it is null") {
        storedDatabase { store ->
            for ((index, answer) in listOf(JsonPrimitive(1), null).withIndex()) {
                val key = "owner-$index"
                val output = StoredAddress("owned-result-$index")
                store.advanceScan(
                    store.startScan(key),
                    null,
                    listOf(StoredDependent(key, emptyMap(), setOf(output))),
                    finished = true,
                ) shouldBe true
                val work = store.work(1).single()
                val derived = store.view("publication", emptyMap())
                derived.produce(work.key, output, answer)
                store.complete(work, derived.result()) shouldBe true
                for ((sequence, value) in listOf(JsonPrimitive(2), null).withIndex()) {
                    val other = store.view("publication", emptyMap())
                    other.set(output, value)
                    store.commit(StoredSubmission(key, sequence.toLong() + 1), other.result()) shouldBe
                        StoredCommit.Decided(Refused("Stored value is maintained by a rule"))
                }
                store.get(output) shouldBe answer
            }
        }
    }

    test("a partial query stays pending for a reserved output with no value row") {
        storedDatabase { store ->
            val player = store.admit("player")
            val entry = store.admit("entry")
            val output = StoredAddress("partial-output", mapOf("player" to setOf("player"), "entry" to setOf("entry")))
            val query = StoredQuery(output.declaration, mapOf("player" to setOf("player")))
            store.advanceScan(
                store.startScan("partial"),
                null,
                listOf(
                    StoredDependent(
                        "partial-work",
                        mapOf(
                            "player" to player,
                            "entry" to entry,
                        ),
                        setOf(output),
                    ),
                ),
                finished = true,
            ) shouldBe
                true
            store.follow("engine", listOf(query), emptySet()).pending shouldBe setOf(output)
            val view = store.view("publication", emptyMap())
            shouldThrow<StoredPending> { view.query(query) }
            view.set(StoredAddress("guarded-output"), JsonPrimitive(1))
            store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Retry
        }
    }

    test("forgetting an invocation owner retires outputs keyed only by another owner") {
        storedDatabase { store ->
            val source = store.admit("source")
            val target = store.admit("target")
            val address = StoredAddress("foreign-owned-result", mapOf("target" to setOf("target")))
            store.advanceScan(
                store.startScan("cross-owner"),
                null,
                listOf(
                    StoredDependent(
                        "cross-owner",
                        mapOf(
                            "source" to source,
                            "target" to target,
                        ),
                        setOf(address),
                    ),
                ),
                finished = true,
            ) shouldBe
                true
            val work = store.work(1).single()
            val view = store.view("publication", work.owners)
            view.produce(work.key, address, JsonPrimitive(1))
            store.complete(work, view.result()) shouldBe true
            store.purge("source", forget = true) shouldBe true
            store.get(address) shouldBe null
            store.outputs(work.key) shouldBe emptySet()
            store.lifetime("target") shouldBe target
        }
    }

    test("following a pending answer promotes its producer ahead of background work") {
        storedDatabase { store ->
            val early = StoredAddress("early")
            val demanded = StoredAddress("demanded")
            store.advanceScan(
                store.startScan("priority"),
                null,
                listOf(
                    StoredDependent("early", emptyMap(), setOf(early)),
                    StoredDependent("late", emptyMap(), setOf(demanded)),
                ),
                finished = true,
            ) shouldBe true
            store.follow("engine", listOf(StoredQuery(demanded.declaration)), emptySet())
            store.work(1).single().key shouldBe "late"
        }
    }

    test("provider watches replay current state independently and stop before storage closes") {
        storedDatabase { store ->
            fun source(
                name: String,
                sourceState: kotlinx.coroutines.flow.MutableStateFlow<com.typewritermc.events.RuleAnswer<String>>,
            ): com.typewritermc.events.RuleProvider =
                object : com.typewritermc.events.RuleProvider {
                    override val id = name
                    override val inputs = emptyList<com.typewritermc.events.RuleInput>()
                    override val result = kotlin.reflect.typeOf<String>()
                    override val state = sourceState

                    override suspend fun resolve(values: List<Any?>): Any? =
                        (state.value as? com.typewritermc.events.RuleAnswer.Ready)?.value
                }
            val firstState =
                kotlinx.coroutines.flow.MutableStateFlow<com.typewritermc.events.RuleAnswer<String>>(
                    com.typewritermc.events.RuleAnswer.Pending,
                )
            val secondState =
                kotlinx.coroutines.flow.MutableStateFlow<com.typewritermc.events.RuleAnswer<String>>(
                    com.typewritermc.events.RuleAnswer
                        .Ready("current"),
                )
            val first = source("first", firstState)
            val second = source("second", secondState)
            val watching = StoredProviderStates(store, listOf(first, second))
            try {
                withTimeout(5_000) { while (store.providerToken(second.id) != "current") kotlinx.coroutines.yield() }
                store.providerToken(first.id) shouldBe null
                val linked =
                    com.typewritermc.events.RuleBindings(listOf(first)).link(
                        listOf(
                            com.typewritermc.events.RuleInput("required", kotlin.reflect.typeOf<Int>()),
                            com.typewritermc.events.RuleInput("external", kotlin.reflect.typeOf<String>()),
                        ),
                        listOf(com.typewritermc.events.RuleSlot("required", kotlin.reflect.typeOf<Int>())),
                        use = RuleUse.Maintained,
                    )
                val excluded = store.view("publication", emptyMap())
                linked.resolveStored(mapOf("required" to null), excluded, watching) shouldBe null
                excluded.result().providers shouldBe emptyMap()

                secondState.value =
                    com.typewritermc.events.RuleAnswer
                        .Ready("next")
                withTimeout(5_000) { while (store.providerToken(second.id) != "next") kotlinx.coroutines.yield() }
                watching.close()
                secondState.value =
                    com.typewritermc.events.RuleAnswer
                        .Ready("after-close")
                store.providerToken(second.id) shouldBe "next"
            } finally {
                watching.close()
            }
        }
    }

    test("an executable change makes old answers pending and fences an in-flight evaluation") {
        storedDatabase { store ->
            store.executable("first")
            val output = StoredAddress("executable-output")
            store.advanceScan(
                store.startScan("code"),
                null,
                listOf(StoredDependent("code-work", emptyMap(), setOf(output))),
                finished = true,
            ) shouldBe
                true
            val work = store.work(1).single()
            val view = store.view("publication", emptyMap())
            view.produce(work.key, output, JsonPrimitive(1))
            store.complete(work, view.result()) shouldBe true
            val stale = store.view("publication", emptyMap())
            stale.set(StoredAddress("other"), JsonPrimitive(1))
            store.executable("second")
            store.follow("engine", listOf(StoredQuery(output.declaration)), emptySet()).pending shouldBe setOf(output)
            store.commit(StoredSubmission("engine", 1), stale.result()) shouldBe StoredCommit.Retry
        }
    }

    test("provider tokens make disconnected answers pending and fence an in-flight computation") {
        storedDatabase { store ->
            val output = StoredAddress("external-output")
            store.providerState(
                "external",
                com.typewritermc.events.RuleAnswer
                    .Ready("first"),
            )
            store.invalidations(100).forEach { store.acknowledge(it.id) }
            store.advanceScan(
                store.startScan("provider"),
                null,
                listOf(StoredDependent("external-work", emptyMap(), setOf(output))),
                finished = true,
            ) shouldBe
                true
            val work = store.work(1).single()
            val view = store.view("publication", emptyMap())
            view.provider("external") shouldBe "first"
            view.produce(work.key, output, JsonPrimitive(1))
            store.complete(work, view.result()) shouldBe true
            store.invalidations(100).forEach { store.acknowledge(it.id) }
            store.providerState("external", com.typewritermc.events.RuleAnswer.Pending)
            store.follow("engine", listOf(StoredQuery(output.declaration)), emptySet()).pending shouldBe setOf(output)
            val event = store.invalidations(1).single()
            val page = store.dependencyPage(event, 10)
            page.bindings.map { it.key } shouldBe listOf(work.key)
            store.advanceInvalidation(event, page, emptyList()) shouldBe true
            store.providerState(
                "external",
                com.typewritermc.events.RuleAnswer
                    .Ready("second"),
            )
            val next = store.work(1).single()
            val stale = store.view("publication", next.owners)
            stale.provider("external") shouldBe "second"
            stale.produce(next.key, output, JsonPrimitive(2))
            store.providerState(
                "external",
                com.typewritermc.events.RuleAnswer
                    .Ready("third"),
            )
            store.complete(next, stale.result()) shouldBe false
        }
    }

    test("an observed owner's reset invalidates a computation even when that owner has no rows") {
        storedDatabase { store ->
            store.admit("source")
            val target = store.admit("target")
            store.invalidations(100).forEach { store.acknowledge(it.id) }
            val input = StoredAddress("input", mapOf("owner" to setOf("source")))
            val output = StoredAddress("output", mapOf("owner" to setOf("target")))
            store.advanceScan(
                store.startScan("initial"),
                null,
                listOf(StoredDependent("dependent", mapOf("target" to target), setOf(output))),
                finished = true,
            ) shouldBe
                true
            val work = store.work(1).single()
            val view = store.view("publication", work.owners)
            view.get(input) shouldBe null
            view.produce(work.key, output, JsonPrimitive(1))
            store.complete(work, view.result()) shouldBe true
            store.invalidations(100).forEach { store.acknowledge(it.id) }
            store.purge("source", false) shouldBe true
            val event = store.invalidations(1).single()
            store.dependencyPage(event, 10).bindings.map { it.key } shouldBe listOf("dependent")
        }
    }

    test("what depends on a change is given once and in order, page by page, however each of them depends on it") {
        storedDatabase { store ->
            store.publication("publication")
            store.admit("source")
            store.providerState(
                "external",
                com.typewritermc.events.RuleAnswer
                    .Ready("first"),
            )
            val coins = StoredAddress("coins")
            val reads =
                mapOf<String, StoredView.() -> Unit>(
                    "a" to { get(StoredAddress("other", mapOf("owner" to setOf("source")))) },
                    "b" to {
                        get(coins)
                        query(StoredQuery("coins"))
                        provider("external")
                    },
                    "c" to { get(StoredAddress("unrelated")) },
                    "d" to { provider("external") },
                    "e" to { query(StoredQuery("coins")) },
                )
            val dependents = reads.keys.map { StoredDependent(it, emptyMap(), setOf(StoredAddress("output $it"))) }
            store.advanceScan(store.startScan("initial"), null, dependents, finished = true) shouldBe true
            for (work in store.work(10)) {
                val view = store.view("publication", work.owners)
                view.apply(reads.getValue(work.key))
                view.produce(work.key, StoredAddress("output ${work.key}"), JsonPrimitive(1))
                store.complete(work, view.result()) shouldBe true
            }
            val changed = mapOf(coins to StoredChange.Moved)
            val event = StoredInvalidation(1, changed, population = setOf("source"), providers = setOf("external"))

            val first = store.dependencyPage(event, 2)
            val last = store.dependencyPage(event.copy(cursor = first.cursor), 2)

            listOf(first, last).map { page -> page.bindings.map { it.key } } shouldBe listOf(listOf("a", "b"), listOf("d", "e"))
            listOf(first, last).map { it.finished } shouldBe listOf(false, true)
        }
    }

    test("a page of what depends on a change counts each once, however many of the changed rows it reads") {
        storedDatabase { store ->
            val changed = listOf("coins", "level", "guild").map { StoredAddress(it) }
            val dependents = listOf("a", "b", "c", "d").map { StoredDependent(it, emptyMap(), setOf(StoredAddress("output $it"))) }
            store.advanceScan(store.startScan("initial"), null, dependents, finished = true) shouldBe true
            for (work in store.work(10)) {
                val view = store.view("publication", work.owners)
                changed.forEach(view::get)
                view.produce(work.key, StoredAddress("output ${work.key}"), JsonPrimitive(1))
                store.complete(work, view.result()) shouldBe true
            }
            val event = StoredInvalidation(1, changed.associateWith { StoredChange.Moved })

            val first = store.dependencyPage(event, 2)
            val last = store.dependencyPage(event.copy(cursor = first.cursor), 2)

            listOf(first, last).map { page -> page.bindings.map { it.key } } shouldBe listOf(listOf("a", "b"), listOf("c", "d"))
            listOf(first, last).map { it.finished } shouldBe listOf(false, true)
        }
    }

    test("the rows a change empties itself are counted once each, however much of what ends they point to") {
        storedDatabase(emptiedAtOnce = 2) { store ->
            val ending = setOf("party", "guild")
            val rows = listOf("shown", "leader", "rival").map { StoredAddress(it) }
            val view = store.view("publication", emptyMap())
            rows.forEach { view.set(it, JsonPrimitive(1)) }
            val pointing = rows.associateWith { listOf(Mention(ending, ValuePath.root, leavesNull = false)) }
            store.commit(StoredSubmission("engine", 1), view.result().copy(mentions = pointing)) shouldBe StoredCommit.Decided(Committed)

            val (_, others) = store.mentioning(ending, guarded = emptySet())
            others.size shouldBe 2
        }
    }

    test("a change that was read before its thing ended starts nothing for that thing any more") {
        storedDatabase { store ->
            val row = StoredAddress("stats")
            val made = store.view("publication", emptyMap())
            made.set(row, JsonPrimitive(1))
            made.subscribe(row, StoredFollowing(setOf(row), listOf(ResourceIdentity<Resource>(ResourceId("event")))))
            store.commit(StoredSubmission("engine", 1), made.result()) shouldBe StoredCommit.Decided(Committed)

            fun schedule(change: StoredInvalidation) =
                store.advanceInvalidation(
                    change,
                    store.dependencyPage(change, 10),
                    change.subscribers.keys.map { StoredDependent("event", emptyMap(), after = change.after) },
                )
            val read = store.invalidations(1).single()
            val drop = store.view("publication", emptyMap())
            drop.mentioning("thing", emptySet())
            drop.stored(row)
            drop.end("thing", row, emptySet())
            store.commit(StoredSubmission("engine", 2), drop.result()) shouldBe StoredCommit.Decided(Committed)

            schedule(read) shouldBe false
            while (true) schedule(store.invalidations(1).firstOrNull() ?: break) shouldBe true
            store.work(10).shouldBeEmpty()
        }
    }

    test("what a change points to is known to have ended for as long as its event waits, and no longer") {
        storedDatabase { store ->
            store.admit("player")
            store.acknowledge(store.invalidations(1).single().id)
            val source = StoredAddress("source")
            val change = store.view("publication", emptyMap())
            change.set(source, JsonPrimitive(1))
            store.commit(StoredSubmission("engine", 1), change.result()) shouldBe StoredCommit.Decided(Committed)
            val event = store.invalidations(1).single()

            fun ended() = store.view("publication", emptyMap()).endedSince(event.id, setOf("player", "other"))
            ended() shouldBe emptySet()
            store.purge("player", forget = true) shouldBe true

            // Nothing is left to clean up, so what is still known holds up nothing.
            fun cleaned() = store.outdated() shouldBe null
            cleaned()
            ended() shouldBe setOf("player")
            store.advanceInvalidation(
                event,
                store.dependencyPage(event, 10),
                listOf(StoredDependent("event", emptyMap(), after = event.after, asksWhatEnded = true)),
            ) shouldBe true
            store.invalidations(10).forEach { store.acknowledge(it.id) }
            cleaned()
            ended() shouldBe setOf("player")

            val work = store.work(1).single()
            store.complete(work, store.view("publication", emptyMap()).result()) shouldBe true
            cleaned()
            ended() shouldBe emptySet()
        }
    }

    test("an event is evaluated again when what its change points to ends before it is stored") {
        val ends =
            mapOf<String, (StoredRepository) -> Unit>(
                "player" to { store -> store.purge("player", forget = true) shouldBe true },
                "thing" to { store ->
                    val row = StoredAddress("thing")
                    val drop = store.view("publication", emptyMap())
                    drop.mentioning("thing", emptySet())
                    drop.stored(row)
                    drop.end("thing", row, emptySet())
                    store.commit(StoredSubmission("engine", 2), drop.result()) shouldBe StoredCommit.Decided(Committed)
                },
            )
        for ((what, end) in ends) {
            storedDatabase { store ->
                store.admit("player")
                store.acknowledge(store.invalidations(1).single().id)
                val change = store.view("publication", emptyMap())
                change.set(StoredAddress("source"), JsonPrimitive(1))
                store.commit(StoredSubmission("engine", 1), change.result()) shouldBe StoredCommit.Decided(Committed)
                val event = store.invalidations(1).single()
                val seed = StoredDependent("event", emptyMap(), after = event.after, asksWhatEnded = true)
                store.advanceInvalidation(event, store.dependencyPage(event, 10), listOf(seed)) shouldBe true
                val work = store.work(1).single()

                fun evaluated(gone: Set<String>): StoredEvaluation {
                    val view = store.view("publication", work.owners)
                    view.endedSince(work.earliest, setOf(what)) shouldBe gone
                    return view.result()
                }
                val early = evaluated(gone = emptySet())
                end(store)
                store.complete(work, early) shouldBe false
                store.complete(work, evaluated(gone = setOf(what))) shouldBe true
            }
        }
    }

    test("a delayed occurrence cannot write to a recipient reset since the event") {
        storedDatabase { store ->
            store.admit("recipient")
            store.acknowledge(store.invalidations(1).single().id)
            val notice = StoredAddress("notice")
            val target = StoredAddress("reward", mapOf("1owner" to setOf("recipient")))
            val initial = store.view("publication", emptyMap())
            initial.set(notice, JsonPrimitive(true))
            store.commit(StoredSubmission("engine", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
            val event = store.invalidations(1).single()
            store.purge("recipient", false) shouldBe true
            val seed = StoredDependent("delivery", emptyMap(), after = event.after)
            store.advanceInvalidation(event, store.dependencyPage(event, 10), listOf(seed)) shouldBe true
            val work = store.work(1).single()
            val delayed = store.view("publication", work.owners)
            delayed.set(target, JsonPrimitive(1))
            store.complete(work, delayed.result()) shouldBe true
            store.get(target) shouldBe null
            store.work(1) shouldBe emptyList()
        }
    }

    test("admission and publication fence missing answers before discovery starts") {
        storedDatabase { store ->
            val address = StoredAddress("owed", mapOf("1owner" to setOf("player")))
            val query = StoredQuery(address.declaration, address.keys)
            val scans = mapOf("initial" to setOf("owed"))
            store.installScans("publication", scans.keys, scans) shouldBe true
            store.advanceScan(store.scans(1).single(), null, emptyList(), finished = true) shouldBe true
            store.admit("player")
            store.follow("engine", listOf(query), setOf("player")).pending shouldBe setOf(address)
            shouldThrow<StoredPending> { store.get(address) }
            store.get(StoredAddress("coins")) shouldBe null
            store.acknowledge(store.invalidations(1).single().id)
            store.get(address) shouldBe null
            store.publication("next")
            shouldThrow<StoredPending> { store.get(address) }
            store.installScans("next", emptySet()) shouldBe true
            store.get(address) shouldBe null
        }
    }

    test("an unvisited derived address is pending until its declaration scan finishes") {
        storedDatabase { store ->
            val address = StoredAddress("new-derived")
            store.installScans("publication", setOf("derive-scan"), mapOf("derive-scan" to setOf(address.declaration))) shouldBe true
            store.follow("engine", listOf(StoredQuery(address.declaration)), emptySet()).pending shouldBe setOf(address)
            val scan = store.scans(1).single()
            store.advanceScan(scan, null, emptyList(), finished = true) shouldBe true
            store.follow("engine", listOf(StoredQuery(address.declaration)), emptySet()).pending shouldBe emptySet()
        }
    }

    test("reset renews descendants and forget removes them without removing other owners") {
        storedDatabase { store ->
            store.admit("player")
            val other = store.admit("other")
            val session = store.admit("session", setOf("player"))
            val step = store.admit("step", setOf("session", "other"))
            store.purge("player", false) shouldBe true
            check(checkNotNull(store.lifetime("session")) != session)
            check(checkNotNull(store.lifetime("step")) != step)
            store.purge("player", true) shouldBe true
            store.population() shouldBe setOf("other")
            store.lifetime("other") shouldBe other
        }
    }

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

    test("a failed evaluator cannot fail other engines sharing its retry chain") {
        storedDatabase { store ->
            coroutineScope {
                val coins = StoredAddress("coins")
                val writer = StoredWriter(store)
                val ready = CompletableDeferred<Unit>()
                var started = 0
                val jobs =
                    List(6) { index ->
                        async {
                            var first = true
                            try {
                                writer.submit(StoredSubmission("engine$index", 1), "publication", emptyMap()) {
                                    val before = get(coins)?.jsonPrimitive?.content?.toInt() ?: 0
                                    if (first) {
                                        first = false
                                        if (++started == 6) ready.complete(Unit)
                                        ready.await()
                                    } else if (index == 3) {
                                        error("bad evaluator")
                                    }
                                    set(coins, JsonPrimitive(before + 1))
                                }
                            } catch (failure: IllegalStateException) {
                                check(index == 3 && failure.message == "bad evaluator") { "Other engine failed: $index" }
                                null
                            }
                        }
                    }
                jobs.map { it.await() }.count { it == Committed } shouldBe 5
                store.get(coins) shouldBe JsonPrimitive(5)
            }
        }
    }

    test("contending submissions retry in chains while unrelated work stays independent") {
        storedDatabase { store ->
            coroutineScope {
                val coins = StoredAddress("coins")
                val evaluations =
                    java.util.concurrent.atomic
                        .AtomicInteger()
                val started = CompletableDeferred<Unit>()
                val count = 12
                val writer = StoredWriter(store)
                val jobs =
                    List(count) { index ->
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

    test("a write that read an owner before their reset is evaluated again, even when the value becomes equal again") {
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
            store.commit(StoredSubmission("old", 1), old.result()) shouldBe StoredCommit.Retry
            store.view("publication", emptyMap()).get(StoredAddress("global")) shouldBe null
        }
    }

    test("work that waits while a row changes again keeps what the row was at first and what it became last") {
        storedDatabase { store ->
            val address = StoredAddress("coins")
            for (next in 1L..2L) {
                val view = store.view("publication", emptyMap())
                view.set(address, JsonPrimitive(next))
                store.commit(StoredSubmission("engine", next), view.result()) shouldBe StoredCommit.Decided(Committed)
                val change = store.invalidations(1).single()
                val said = change.changes.getValue(address) as StoredChange.Told
                val seed =
                    StoredDependent("event", emptyMap(), after = mapOf(address to said.after), before = mapOf(address to said.before))
                store.advanceInvalidation(change, store.dependencyPage(change, 10), listOf(seed)) shouldBe true
            }

            val work = store.work(1).single()
            work.before shouldBe mapOf(address to null)
            work.after shouldBe mapOf(address to JsonPrimitive(2))
        }
    }

    test("an older derived run cannot clear a later invalidation") {
        storedDatabase { store ->
            val address = StoredAddress("coins")
            val view = store.view("publication", emptyMap())
            view.set(address, JsonPrimitive(4))
            store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
            store.invalidations(10).single().changes[address] shouldBe StoredChange.Told(before = null, after = JsonPrimitive(4))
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
            store.acknowledge(invalidation.id)
            store.acknowledge(second.id)
            store.work(10).single() shouldBe current
            store.complete(current, store.view("publication", emptyMap()).result()) shouldBe true
            store.work(10) shouldBe emptyList()
        }
    }

    test("a query for a value finds the rows that hold it, also as a write changed them, and a row that joins them makes it run again") {
        storedDatabase { store ->
            val (red, blue) = JsonPrimitive("red") to JsonPrimitive("blue")
            val rows =
                listOf("first", "second", "third").map {
                    store.admit(it)
                    StoredAddress("team", mapOf("1player" to setOf(it)))
                }
            val seed = store.view("publication", emptyMap())
            rows.zip(listOf(red, red, blue)).forEach { (row, team) -> seed.set(row, team) }
            store.commit(StoredSubmission("engine", 1), seed.result()) shouldBe StoredCommit.Decided(Committed)

            val reds = StoredQuery("team", holding = red)
            val view = store.view("publication", emptyMap())
            view.query(reds).keys shouldBe setOf(rows[0], rows[1])
            view.set(rows[0], blue)
            view.set(rows[2], red)
            view.query(reds).keys shouldBe setOf(rows[1], rows[2])

            val counting = store.view("publication", emptyMap())
            counting.set(StoredAddress("count"), JsonPrimitive(counting.query(reds).size))
            store.commit(StoredSubmission("engine", 2), view.result()) shouldBe StoredCommit.Decided(Committed)
            store.commit(StoredSubmission("engine", 3), counting.result()) shouldBe StoredCommit.Retry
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

    test("refusals are kept newest first and in a bounded number, until an owner they are about is reset") {
        storedDatabase(keptRefusals = 2) { store ->
            val source = StoredAddress("source")
            val player = StoredAddress("balance", mapOf("1player" to setOf("player")))
            store.admit("player")
            store.invalidations(10).forEach { store.acknowledge(it.id) }

            fun refuse(
                key: String,
                sequence: Long,
                about: StoredAddress? = null,
            ) {
                val initial = store.view("publication", emptyMap())
                initial.set(source, JsonPrimitive(sequence))
                store.commit(StoredSubmission("engine", sequence), initial.result()) shouldBe StoredCommit.Decided(Committed)
                val event = store.invalidations(10).single()
                val occurrence = StoredDependent(key, emptyMap(), after = mapOf(source to JsonPrimitive(sequence)))
                store.advanceInvalidation(event, store.dependencyPage(event, 10), listOf(occurrence)) shouldBe true
                val refused = store.view("publication", emptyMap())
                about?.let(refused::get)
                refused.require(false, "Refused $key")
                store.complete(store.work(10).single(), refused.result()) shouldBe true
            }
            refuse("first", 1)
            refuse("second", 2)
            refuse("third", 3, about = player)
            store.refusals(10).map { it.key } shouldBe listOf("third", "second")

            store.purge("player", forget = false) shouldBe true
            store.refusals(10).map { it.key } shouldBe listOf("second")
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
            store.refusals(10).map { it.key to it.reason } shouldBe listOf("handler" to "Not ready")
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

    test("a lost decision, derived work and the reason of a refusal survive closing and reopening SurrealKV") {
        val address = StoredAddress("coins")
        val submission = StoredSubmission("engine", 1)
        durableStore { open ->
            open { store ->
                store.publication("publication")
                val view = store.view("publication", emptyMap())
                view.set(address, JsonPrimitive(4))
                store.commit(submission, view.result()) shouldBe StoredCommit.Decided(Committed)
                val event = store.invalidations(10).single()
                val occurrence = StoredDependent("refused", emptyMap(), after = mapOf(address to JsonPrimitive(4)))
                store.advanceInvalidation(
                    event,
                    store.dependencyPage(event, 10).copy(cursor = "next", finished = false),
                    listOf(occurrence),
                ) shouldBe
                    true
                val refused = store.view("publication", emptyMap())
                refused.require(false, "The wall is full")
                store.complete(store.work(10).single(), refused.result()) shouldBe true
                store.schedule(event.id, "owed", emptyMap()) shouldBe true
                val scan = store.startScan("offline")
                store.advanceScan(scan, "player", emptyList(), finished = false) shouldBe true
            }
            open { store ->
                store.decision(submission) shouldBe Committed
                store.view("publication", emptyMap()).get(address) shouldBe JsonPrimitive(4)
                store.work(10).single().key shouldBe "owed"
                store.prefix("engine") shouldBe 1L
                store.scans(10).single().cursor shouldBe "player"
                store.refusals(10).map { it.reason } shouldBe listOf("The wall is full")
            }
        }
    }

    test("a deadline ends once when SurrealKV closes before its admission, before its completion and after it") {
        val forging = StoredAddress("forging")
        val ending = StoredAddress("ending")
        val paid = StoredAddress("paid")
        val soon = Instant.parse("2026-01-01T00:00:00Z")
        val later = soon.plusSeconds(60)
        durableStore { open ->
            open { store ->
                store.publication("publication")
                val view = store.view("publication", emptyMap())
                for ((address, at) in listOf(ending to soon, forging to later)) {
                    view.set(address, JsonPrimitive(true))
                    view.arm(address, mapOf("job" to at))
                }
                store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
                store.admitDeadlines(setOf("job"), soon, 10) shouldBe 1
            }
            open { store ->
                store.work(10).map { it.deadline?.address } shouldBe listOf(ending)
                store.admitDeadlines(setOf("job"), later, 10) shouldBe 1
                val work = store.work(10)
                work.map { it.deadline?.address }.toSet() shouldBe setOf(ending, forging)
                for (end in work) {
                    val address = checkNotNull(end.deadline).address
                    val view = store.view("publication", end.owners)
                    view.set(paid, JsonPrimitive((view.get(paid)?.jsonPrimitive?.int ?: 0) + 1))
                    view.set(address, null)
                    view.arm(address, mapOf("job" to null))
                    store.complete(end, view.result()) shouldBe true
                }
            }
            open { store ->
                store.admitDeadlines(setOf("job"), later, 10) shouldBe 0
                store.work(10).shouldBeEmpty()
                listOf(ending, forging).map(store::get) shouldBe listOf(null, null)
                store.get(paid) shouldBe JsonPrimitive(2)
            }
        }
    }
}

/** A SurrealKV store in files. Every `open` of [body] closes the database again, as a realm that stops does. */
private fun durableStore(body: (open: ((StoredRepository) -> Unit) -> Unit) -> Unit) =
    inMemoryFolder("stored_reopen") { directory ->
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
        telemetry.use {
            body { use ->
                telemetry.telemetry
                    .mainSpanBlocking(
                        name = "test.stored.reopen",
                        unhandledFailureSlug = ErrorSlug.of("test-stored-reopen-failed"),
                    ) {
                        provider.connect()
                    }.use { use(StoredRepository(it)) }
            }
        }
    }

/** What the change made of each row, as an event is told. */
private val StoredInvalidation.after get() = changes.mapValues { (_, change) -> (change as StoredChange.Told).after }
