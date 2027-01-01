package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import com.typewritermc.stored.Committed
import com.typewritermc.testing.routes.FixtureSkills
import com.typewritermc.testing.routes.ReportFixtureSkills
import com.typewritermc.testing.routes.fixtureSkills
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.ints.shouldBeLessThan
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.JsonPrimitive

private const val SERVER = "server"

/** A database on TiKV asks for up to a thousand rows in one answer, which may hold 4 MB. */
private const val LARGEST_ROW = 4 * 1024 * 1024 / 1_000

private val MANY = (1..5_000).associate { "skill number $it" to it }

/** The server is there, and as in a realm that runs, nothing acts on a single change of its report. */
private suspend fun QuietRealm.beginReports() {
    store.tell(emptySet())
    start(SERVER)
    beginAs(SERVER, "run")
}

private suspend fun QuietRealm.report(skills: Map<String, Int>) =
    submit("run", ReportFixtureSkills(FixtureSkills(engine(SERVER), skills), "run"), SERVER) shouldBe Committed

private fun Surreal.texts(query: String): List<String> = query(query).take(0).getArray().map { it.toString() }

/** Every row that is read together with others of its table. */
private fun Surreal.listed(): List<String> =
    listOf("stored_value", "stored_invalidation", "stored_work", "stored_dependency").flatMap { texts("SELECT * FROM $it;") }

private val LONG = StoredText("long ".repeat(20_000))

/** A row of each table that holds text of any length, with [text] everywhere it may be. */
private fun rowsHolding(text: StoredText): Map<String, Map<String, Any?>> =
    mapOf(
        "stored_value" to
            mapOf(
                "address" to "a",
                "declaration" to "a",
                "path" to "[]",
                "owners" to emptyList<String>(),
                "bindings" to emptyList<String>(),
                "mentions" to emptyList<String>(),
                "at" to 1L,
                "value" to text,
                "mentioned" to text,
            ),
        "stored_invalidation" to
            mapOf(
                "sequence" to 1L,
                "sources" to emptyList<String>(),
                "population" to emptyList<String>(),
                "providers" to emptyList<String>(),
                "led" to "[]",
                "changes" to text,
                "subscribers" to text,
                "lifetimes" to text,
            ),
        "stored_work" to
            mapOf(
                "key" to "a",
                "token" to "a",
                "owners" to "{}",
                "owner_keys" to emptyList<String>(),
                "earliest" to 1L,
                "priority" to 0L,
                "turn" to 0L,
                "led" to "[]",
                "before" to text,
                "after" to text,
            ),
        "stored_dependency" to
            mapOf(
                "key" to "a",
                "owners" to "{}",
                "publication" to "a",
                "evidence" to text,
            ) +
            listOf("owner_keys", "exact", "queries", "declarations", "absent_owners", "observed_owner_keys", "providers")
                .associateWith { emptyList<String>() },
    )

private fun Surreal.beside(): List<String> = query("SELECT VALUE text FROM stored_text;").take(0).getArray().map { it.getString() }

val StoredSizeTest by testSuite {
    test("a large report is stored once and close to what it says, and no row that is listed with others is large") {
        quietRealm {
            beginReports()
            report(MANY)

            (stored(codec.wire(fixtureSkills(engine(SERVER)).place)) as FixtureSkills).skills shouldBe MANY
            database.listed().maxOf { it.length } shouldBeLessThan LARGEST_ROW
            val said = MANY.entries.sumOf { (name, level) -> name.length + level.toString().length }
            database.beside().sumOf { it.length } shouldBeLessThan said * 2
        }
    }

    test("a report that is replaced or ends leaves nothing behind") {
        quietRealm {
            beginReports()
            report(MANY)
            val first = database.beside().shouldNotBeEmpty().size

            report(MANY - "skill number 1")
            database.beside().size shouldBe first

            report(mapOf("mining" to 1))
            database.beside().shouldBeEmpty()

            report(MANY)
            start("another")
            database.beside().shouldBeEmpty()
        }
    }

    test("long text goes with its row, and once its row says something else, wherever it is") {
        storedRows { database, _ ->
            for ((table, row) in rowsHolding(LONG)) {
                withClue(table) {
                    database.inTransaction { it.put(table, "row", row) }
                    database.beside().sumOf { it.length } shouldBe row.values.count { it === LONG } * LONG.text.length

                    database.inTransaction { it.put(table, "row", rowsHolding(StoredText("[]")).getValue(table)) }
                    database.beside().shouldBeEmpty()

                    database.inTransaction { it.put(table, "row", row) }
                    database.inTransaction { it.delete(table, "row") }
                    database.beside().shouldBeEmpty()
                }
            }
        }
    }

    test("a value computed from many rows has in its own row only what finds it") {
        storedRows { database, store ->
            val dependent = StoredDependent("sum", emptyMap(), setOf(StoredAddress("sum")))
            store.advanceScan(store.startScan("initial"), null, listOf(dependent), finished = true) shouldBe true
            val view = store.view("publication", emptyMap())
            val read = (1..20).map { StoredAddress("row $it") }
            read.forEach { view.get(it) }
            view.produce("sum", StoredAddress("sum"), JsonPrimitive(1))
            store.complete(store.work(1).single(), view.result()) shouldBe true

            checkNotNull(store.proof("sum")).direct.keys shouldBe read.toSet()
            database.texts("SELECT * FROM stored_dependency;").single().length shouldBeLessThan LARGEST_ROW
        }
    }

    test("text of any length comes back as it was stored, whatever is in it and wherever it is cut") {
        quietRealm {
            val address = StoredAddress("note")
            var sequence = 0L
            for (sign in listOf("a", "é", "€", "🦀", "\"", "\\", "\u0000")) {
                for (length in listOf(0, 1, 170, 171, 255, 256, 511, 512, 513, 32_767, 32_768, 32_769, 100_001)) {
                    withClue("$length of $sign") {
                        // One letter in front moves where a sign of two halves is cut.
                        for (text in listOf(sign.repeat(length), "b" + sign.repeat(length))) {
                            val view = store.view(store.publication(), emptyMap())
                            view.set(address, JsonPrimitive(text))
                            store.commit(StoredSubmission("writer", ++sequence), view.result()) shouldBe StoredCommit.Decided(Committed)
                            store.get(address) shouldBe JsonPrimitive(text)
                        }
                    }
                }
            }
        }
    }

    test("a change names the row it changed, and says what it made of it only when someone acts on that change") {
        storedDatabase { store ->
            val (followed, other) = StoredAddress("followed") to StoredAddress("other")
            store.tell(setOf(followed.declaration))
            val view = store.view("publication", emptyMap())
            listOf(followed, other).forEach { view.set(it, JsonPrimitive(1)) }
            store.commit(StoredSubmission("engine", 1), view.result()) shouldBe StoredCommit.Decided(Committed)

            store.invalidations(1).single().changes shouldBe
                mapOf(followed to StoredChange.Told(before = null, after = JsonPrimitive(1)), other to StoredChange.Moved)
        }
    }
}
