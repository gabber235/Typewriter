package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.JsonPrimitive

val StoredMaintenanceLivenessTest by testSuite {
    test("a duplicate binding cannot poison journal admission or unrelated maintenance") {
        withStoredDatabase { store ->
            val result = StoredAddress("total")
            val unrelated = StoredAddress("unrelated")
            val maintenance =
                StoredMaintenance(
                    store,
                    bindings = { _, _ -> emptyList() },
                    changed = { event ->
                        if ("source" in event.population) {
                            listOf(
                                StoredDependent("first", emptyMap(), setOf(result)),
                                StoredDependent("duplicate", emptyMap(), setOf(result)),
                                StoredDependent("unrelated", emptyMap(), setOf(unrelated)),
                            )
                        } else {
                            emptyList()
                        }
                    },
                    evaluate = { work, view ->
                        val output = store.outputs(work.key).single()
                        view.produce(work.key, output, JsonPrimitive(if (work.key == "first") 1 else 3))
                    },
                    pageSize = 1,
                )
            store.admit("source")
            repeat(8) { maintenance.step() }
            store.get(result) shouldBe JsonPrimitive(1)
            store.get(unrelated) shouldBe JsonPrimitive(3)
            store.invalidations(1) shouldBe emptyList()
            store.work(1) shouldBe emptyList()
            checkNotNull(store.bindingError("duplicate")).contains("already maintained by first") shouldBe true
            store
                .dependencies(null, 10)
                .bindings
                .map { it.key }
                .toSet() shouldBe setOf("first", "duplicate", "unrelated")
        }
    }

    test("an expired owner binding is skipped without retaining its journal page") {
        withStoredDatabase { store ->
            val expired = store.admit("owner")
            val event = store.invalidations(1).single().id
            store.purge("owner", forget = false)
            val output = StoredAddress("healthy")
            val maintenance =
                StoredMaintenance(
                    store,
                    bindings = { _, _ -> emptyList() },
                    changed = { invalidation ->
                        if (invalidation.id == event) {
                            listOf(
                                StoredDependent("expired", mapOf("owner" to expired), setOf(StoredAddress("expired"))),
                                StoredDependent("healthy", emptyMap(), setOf(output)),
                            )
                        } else {
                            emptyList()
                        }
                    },
                    evaluate = { work, view -> view.produce(work.key, output, JsonPrimitive(1)) },
                    pageSize = 1,
                )
            repeat(8) { maintenance.step() }
            store.get(output) shouldBe JsonPrimitive(1)
            store.outputs("expired") shouldBe emptySet()
            store.invalidations(1) shouldBe emptyList()
        }
    }

    test("blocked scans yield to retirement scans with and without foreground promotion") {
        for (promote in listOf(false, true)) {
            withStoredDatabase { store ->
                val result = StoredAddress("replacement")
                store.executable("old")
                store.advanceScan(
                    store.startScan("old"),
                    null,
                    listOf(StoredDependent("old-work", emptyMap(), setOf(result))),
                    finished = true,
                ) shouldBe true
                val old = store.work(1).single()
                val initial = store.view("publication", emptyMap())
                initial.produce(old.key, result, JsonPrimitive(1))
                store.complete(old, initial.result()) shouldBe true
                store.executable("new")
                store.installScans(
                    "publication",
                    setOf("b.new", "z.old"),
                    mapOf("b.new" to setOf(result.declaration), "z.old" to setOf(result.declaration)),
                ) shouldBe true
                if (promote) store.follow("engine", listOf(StoredQuery(result.declaration)), emptySet())
                val maintenance =
                    StoredMaintenance(
                        store,
                        bindings = { _, _ -> emptyList() },
                        enumerate = { scan, _ ->
                            StoredSeedPage(
                                listOf(
                                    if (scan.key == "b.new") {
                                        StoredDependent("new-work", emptyMap(), setOf(result))
                                    } else {
                                        StoredDependent("old-work", emptyMap())
                                    },
                                ),
                                null,
                                true,
                            )
                        },
                        evaluate = { work, view ->
                            if (work.key == "old-work") {
                                view.retire(work.key)
                            } else {
                                view.produce(work.key, result, JsonPrimitive(2))
                            }
                        },
                        pageSize = 1,
                    )
                maintenance.step() shouldBe true
                repeat(8) {
                    if (promote) store.follow("engine", listOf(StoredQuery(result.declaration)), emptySet())
                    maintenance.step()
                }
                store.get(result) shouldBe JsonPrimitive(2)
                store.outputs("new-work") shouldBe setOf(result)
                store.scans(1) shouldBe emptyList()
            }
        }
    }
}

private suspend fun withStoredDatabase(body: suspend (StoredRepository) -> Unit) {
    Surreal().use { database ->
        database.openTestDatabase("maintenance_liveness")
        database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
        val store = StoredRepository(database)
        store.publication("publication")
        body(store)
    }
}
