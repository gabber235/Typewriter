package com.typewritermc.stored

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.root
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PlainKey
import com.typewritermc.identity.Thing
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Instant

@OptIn(GeneratedSdkApi::class)
val WriteEvaluationTest by testSuite {
    fun <T : Any> slot(name: String) = Settable<T>(Place(Declaration.Declared(name), emptyMap(), ValuePath.root)) { emptyMap() }
    val coins = slot<Int>("coins")
    val names = slot<List<String>>("names")
    val flags = slot<Set<Int>>("flags")
    val scores = slot<Map<String, Int>>("scores")

    test("operations preserve the original expectation and see all earlier edits") {
        val ledger = WriteEvaluation(emptyMap())
        val result =
            ledger.evaluate(
                object : Write {
                    override fun WriteContext.run() {
                        coins.setIfAbsent(3)
                        coins += 2
                        coins *= 4
                        coins.lowerTo(15)
                        coins.raiseTo(17)
                        coins.setIfAbsent(100)
                        names.append("a")
                        names.addAll(listOf("b", "a"))
                        names.remove("a")
                        flags.addAll(listOf(1, 2, 1))
                        flags.removeAll(listOf(2))
                        scores.put("old", 2)
                        scores.put("new", coins.get()!!)
                        scores.remove("old")
                    }
                },
            )
        result.refusal shouldBe null
        result.expected shouldBe result.changes.keys.associateWith { null }
        ledger.read(names) shouldBe listOf("b", "a")
        ledger.read(flags) shouldBe setOf(1)
        ledger.read(scores) shouldBe mapOf("new" to 17)
    }

    test("a realm evaluation loads only the first actual read of each place") {
        val reads = mutableListOf<Place>()
        val ledger =
            WriteEvaluation(load = { key ->
                reads += key
                3
            })
        val result =
            ledger.evaluate(
                object : Write {
                    override fun WriteContext.run() {
                        coins += coins.get()!!
                        coins *= 2
                    }
                },
            )
        result.expected shouldBe mapOf(coins.place to 3)
        result.changes shouldBe mapOf(coins.place to 12)
        reads shouldBe listOf(coins.place)
    }

    test("catching a rejected guard cannot commit writes before or after it") {
        val ledger = WriteEvaluation(mapOf(coins.place to 42))
        val result =
            ledger.evaluate(
                object : GuardedWrite {
                    override fun GuardedTransaction.run() {
                        coins -= 20
                        runCatching { require(false, "Denied") }
                        coins += 10
                    }
                },
            )
        result.refusal shouldBe Refused("Denied")
        result.changes shouldBe emptyMap()
        ledger.read(coins) shouldBe 42
    }

    test("a write rolls the same whenever it is evaluated, and another write rolls something else") {
        fun rolled(run: WriteRun): List<Int> {
            val rolls = mutableListOf<Int>()
            WriteEvaluation(emptyMap(), run).evaluate(
                object : Write {
                    override fun WriteContext.run() {
                        repeat(4) { rolls += random.nextInt() }
                    }
                },
            )
            return rolls
        }
        val first = rolled(WriteRun("first", Instant.EPOCH))
        first.distinct() shouldBe first
        rolled(WriteRun("first", Instant.EPOCH.plusSeconds(5))) shouldBe first
        rolled(WriteRun("second", Instant.EPOCH)).intersect(first.toSet()) shouldBe emptySet()
    }

    test("a write is judged once per place, on its final value and in the order it first wrote them") {
        val judged = mutableListOf<StoredWrite>()
        val ledger = WriteEvaluation(load = { 5.takeIf { _ -> it == coins.place } }, accept = { judged += it })
        ledger.evaluate(
            object : Write {
                override fun WriteContext.run() {
                    coins -= 10
                    names.append("a")
                    coins += 10
                    flags.get()
                    clear(names)
                }
            },
        )
        judged shouldBe listOf(StoredWrite(coins.place, 5, 5), StoredWrite(names.place, null, null))
    }

    test("a refused final value takes every other change of its write with it") {
        val ledger =
            WriteEvaluation(load = { null }, accept = {
                if (it.place ==
                    coins.place
                ) {
                    require((it.value as Int) >= 0, "Insufficient funds")
                }
            })
        val result =
            ledger.evaluate(
                object : Write {
                    override fun WriteContext.run() {
                        names.append("reward")
                        this.set(coins, -1)
                    }
                },
            )
        result.refusal shouldBe Refused("Insufficient funds")
        result.changes shouldBe emptyMap()
        ledger.read(names) shouldBe null
    }

    // Alice and Bob are in the red club, Cas is in the blue one, and the red club has a base.
    val red = Thing<Any?>(ResourceId("Club"), listOf(PlainKey("key", "red")))
    val blue = Thing<Any?>(ResourceId("Club"), listOf(PlainKey("key", "blue")))

    fun row(vararg keys: Pair<String, Identity>) =
        Settable<Any>(
            Place(Declaration.Declared("row"), keys.associate { (role, of) -> role to Owner.One(of) }, ValuePath.root),
        ) { row -> keys.associate { (role, of) -> role to Owner.One(of) } }

    fun member(name: String) = row("player" to PlainIdentity(name))
    val club = Settable<Any>(Place(Declaration.Declared("club"), emptyMap(), ValuePath.root)) { emptyMap() }
    val base = row("club" to red)
    val stored =
        mapOf(
            club.place to "bank",
            base.place to "level 3",
            member("alice").place to listOf(red),
            member("bob").place to listOf(red, blue),
            member("cas").place to listOf(blue),
        )
    val judged = mutableListOf<StoredWrite>()

    fun ledger(limit: Int = 100) =
        WriteEvaluation(
            load = stored::get,
            run = WriteRun("write", Instant.EPOCH),
            mentions =
                object : Mentions {
                    override fun of(thing: Thing<*>) = stored.filterValues { it is List<*> && thing in it }.keys.take(limit)

                    override fun without(
                        thing: Thing<*>,
                        place: Place,
                        value: Any,
                    ) = if (value is List<*>) (value - thing).ifEmpty { null } else value
                },
            accept = { judged += it },
        )

    fun things(body: ThingTransaction.() -> Unit) =
        object : GuardedWrite {
            override fun GuardedTransaction.run() = (this as ThingTransaction).body()
        }

    test("ending a thing takes its row and the rows with it as a key, and empties every mention of it") {
        judged.clear()
        val evaluation = ledger()
        val result =
            evaluation.evaluate(
                things {
                    set(base, "level 4")
                    set(member("cas"), listOf(blue, red))
                    end(red, club.place)
                    listOf(club, base).map { read(it) } shouldBe listOf(null, null)
                    read(member("cas")) shouldBe listOf(blue)
                },
            )
        result.refusal shouldBe null
        result.ended shouldBe listOf(Ending(red, club.place))
        result.changes shouldBe
            mapOf(member("cas").place to listOf(blue), member("alice").place to null, member("bob").place to listOf(blue))
        result.emptied shouldBe setOf(member("alice").place, member("bob").place)
        // A rule sees that an emptied value was empty before too.
        judged.map { it.previous } shouldBe judged.map { it.value }
        evaluation.read(base) shouldBe null
        evaluation.read(member("bob")) shouldBe listOf(blue)
    }

    test("what comes after the end stays, and a mention that was left for later already reads as empty") {
        judged.clear()
        val result =
            ledger(limit = 0).evaluate(
                things {
                    end(red, club.place)
                    read(member("alice")) shouldBe null
                    set(club, "new")
                    set(member("bob"), listOf(red))
                },
            )
        result.changes shouldBe mapOf(club.place to "new", member("bob").place to listOf(red))
        judged shouldBe listOf(StoredWrite(club.place, null, "new"), StoredWrite(member("bob").place, listOf(blue), listOf(red)))
    }

    test("the same write names what it makes the same everywhere, and each time another name") {
        fun names(run: String) =
            buildList {
                WriteEvaluation(emptyMap(), WriteRun(run, Instant.EPOCH)).evaluate(
                    things { for (origin in listOf("a", "a", "b")) add(nextId(origin)) },
                )
            }
        names("first").toSet().size shouldBe 3
        names("first") shouldBe names("first")
        names("second").intersect(names("first").toSet()) shouldBe emptySet()
    }
}

private data class PlainIdentity(
    val name: String,
) : Identity
