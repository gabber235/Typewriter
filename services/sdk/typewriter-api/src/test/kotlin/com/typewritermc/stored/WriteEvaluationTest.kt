package com.typewritermc.stored

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.root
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
}
