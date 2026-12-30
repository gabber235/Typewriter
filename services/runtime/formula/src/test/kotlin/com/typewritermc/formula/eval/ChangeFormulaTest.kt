package com.typewritermc.formula.eval

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.root
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FunctionReads
import com.typewritermc.formula.LiveRead
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.FormulaEnvironment
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.checkChanges
import com.typewritermc.formula.check.constantParts
import com.typewritermc.formula.check.kept
import com.typewritermc.formula.check.keptNames
import com.typewritermc.formula.stableRandom
import com.typewritermc.formula.testing.EvaluationResource
import com.typewritermc.formula.testing.EvaluationWorld
import com.typewritermc.formula.testing.evaluationSite
import com.typewritermc.formula.testing.failure
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.string
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Place
import com.typewritermc.stored.Settable
import com.typewritermc.stored.WriteEvaluation
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toTemplate
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Instant
import kotlin.random.nextInt

@OptIn(GeneratedSdkApi::class)
val ChangeFormulaTest by testSuite {
    val coins = ResourceId("coins")
    val world = EvaluationWorld(listOf(EvaluationResource("coins", int, 0)))
    val balance = Settable<Any>(Place(Declaration.Content(coins, ValuePath.root), emptyMap(), ValuePath.root)) { emptyMap() }
    val variables = VariableRows { variable, _ -> VariableBinding(balance) { 0 }.takeIf { variable == coins } }

    fun checked(source: String) =
        with(world.checking) {
            val refs =
                Regex("coins")
                    .findAll(source)
                    .map {
                        StoredReference(TextSpan(it.range.first, it.range.last + 1), coins)
                    }.toList()
            StoredFormula(source, refs).checkChanges(setOf(coins))
        }

    fun changes(formula: CheckedChanges) =
        object : GuardedWrite {
            override fun GuardedTransaction.run() {
                formula.applyChanges(this, variables, { world.evaluating }, emptyMap(), evaluationSite)
            }
        }

    test("a captured field is evaluated against the current program and its own ordered view") {
        val inputs = mapOf("role" to "captured")
        val operation = com.typewritermc.stored.Changes("entry", "[]", inputs)
        var program = checked("coins += 3")
        val ledger =
            WriteEvaluation(saved = { null }, apply = { field ->
                field.inputs shouldBe inputs
                program.applyChanges(this, variables, { world.evaluating }, emptyMap(), evaluationSite)
            })
        ledger.evaluate(operation).refusal shouldBe null
        program = checked("coins -= 5\nrequire(coins >= 0, \"Insufficient\")")
        ledger.evaluate(operation).refusal?.message shouldBe "Insufficient"
        ledger.read(balance) shouldBe 3
    }

    test("the fixed values of a change can be asked before it runs") {
        val parts = checked("coins = Date(2026, 2, 30).day\nrequire(coins >= 0 && now > now)").formula.tree.constantParts()
        parts.map { with(world.evaluating) { it.evaluate(emptyMap(), evaluationSite) }.failure } shouldBe
            listOf(FormulaFailure.ProviderThrew("There is no day 30 of month 2 in the year 2026."))
    }

    test("a change reads earlier lines and a failed requirement rolls back the entire block") {
        val ledger = WriteEvaluation(emptyMap())

        fun submit(source: String) =
            ledger.evaluate(
                object : GuardedWrite {
                    override fun GuardedTransaction.run() {
                        val formula = checked(source)
                        check(formula.problems.isEmpty()) { formula.problems }
                        formula.applyChanges(this, variables, { world.evaluating }, emptyMap(), evaluationSite)
                    }
                },
            )

        submit("coins ?= 4\nif (coins > 2) coins += coins\ncoins ?= 17").refusal shouldBe null
        ledger.read(balance) shouldBe 8
        submit("coins -= 6\nrequire(coins >= 5, \"Not enough\")").refusal?.message shouldBe "Not enough"
        ledger.read(balance) shouldBe 8
    }

    test("a best score starts from the default and keeps the higher value") {
        val raise = checked("coins = max(coins, 5)")
        check(raise.problems.isEmpty()) { raise.problems }
        for ((stored, expected) in listOf(null to 5, 3 to 5, 9 to 9)) {
            val ledger = WriteEvaluation(emptyMap())
            if (stored != null) ledger.evaluate(changes(checked("coins = $stored")))
            ledger.evaluate(changes(raise)).refusal shouldBe null
            ledger.read(balance) shouldBe expected
        }
    }

    test("a change reads the time of the environment it runs in") {
        val spend = checked("coins += now >= now ? 1 : 0")
        check(spend.problems.isEmpty()) { spend.problems }
        val ledger = WriteEvaluation(emptyMap())
        ledger.evaluate(changes(spend)).refusal shouldBe null
        ledger.read(balance) shouldBe 1
    }

    test("Kotlin and every changes field of one write draw from one stream") {
        val drawn = mutableListOf<Int>()
        val roll = checked("coins = random(1, 1_000_000)")
        val write =
            object : GuardedWrite {
                override fun GuardedTransaction.run() {
                    drawn += random.nextInt(1..1_000_000)
                    repeat(2) {
                        roll.applyChanges(this, variables, { world.evaluating }, emptyMap(), evaluationSite)
                        drawn += read(balance) as Int
                    }
                }
            }
        WriteEvaluation(emptyMap(), WriteRun("write", Instant.EPOCH)).evaluate(write).refusal shouldBe null
        val stream = stableRandom("write")
        drawn shouldBe List(3) { stream.nextInt(1..1_000_000) }
    }

    test("each item in a changes loop sees all preceding assignments") {
        val formula = checked("[1, 2, 3].forEach { coins += it }")
        check(formula.problems.isEmpty()) { formula.problems }
        val ledger = WriteEvaluation(emptyMap())
        ledger.evaluate(changes(formula)).refusal shouldBe null
        ledger.read(balance) shouldBe 6
    }

    test("a change finds the row of a key it is given while it runs, whatever kind of value that is") {
        val scores = EvaluationWorld(listOf(EvaluationResource("coins", int, 0, keys = mapOf("owner" to string))))
        val place = { owner: Any? ->
            Settable<Any>(
                Place(Declaration.Content(ResourceId("coins of $owner"), ValuePath.root), emptyMap(), ValuePath.root),
            ) { emptyMap() }
        }
        val locals = mapOf("owner" to "red", "other" to "blue", "nobody" to null)
        val slots =
            mapOf("owner" to string, "other" to string, "nobody" to nullable(string)).map { (name, type) ->
                FunctionParameterUse(name = name, type = type)
            }

        fun scoring(source: String) =
            with(scores.checking) {
                val references = Regex("coins").findAll(source).map { StoredReference(TextSpan(it.range.first, it.range.last + 1), coins) }
                StoredFormula(source, references.toList()).checkChanges(setOf(coins), slots)
            }
        val rows = VariableRows { _, keys -> VariableBinding(place((locals + keys)["owner"])) { 0 } }
        val ledger = WriteEvaluation(emptyMap())
        val write =
            object : GuardedWrite {
                override fun GuardedTransaction.run() {
                    val source =
                        "other.coins += 2\ncoins(other) += 3\ncoins = coins(other) * 2\n" +
                            "[\"blue\", \"green\"].forEach { it.coins += 1 }"
                    scoring(source).applyChanges(this, rows, { scores.evaluating }, locals, evaluationSite)
                }
            }

        ledger.evaluate(write).refusal shouldBe null

        listOf("red", "blue", "green").associateWith { ledger.read(place(it)) } shouldBe mapOf("red" to 10, "blue" to 6, "green" to 1)
        scoring("nobody?.coins += 1").problems.map { it.code } shouldBe listOf("formula_nullable_read")
        scoring("other.coins = owner").problems.map { it.code } shouldBe listOf("formula_type_mismatch")
    }

    test("a change to a row that was drawn reads and writes that one row") {
        val scores = EvaluationWorld(listOf(EvaluationResource("coins", int, 0, keys = mapOf("owner" to string))))
        val place = { owner: Any? ->
            Settable<Any>(Place(Declaration.Content(ResourceId("$owner's"), ValuePath.root), emptyMap(), ValuePath.root)) { emptyMap() }
        }
        val rows = VariableRows { _, keys -> VariableBinding(place(keys["owner"])) { 0 } }
        val before = mapOf("red" to 100, "blue" to 4)
        for ((change, after) in mapOf("+= 6" to { it: Int -> it + 6 }, "-= 2" to { it - 2 }, "*= 3" to { it * 3 }, "/= 2" to { it / 2 })) {
            val source = "(chance(0.5) ? \"red\" : \"blue\").coins $change"
            val at = source.indexOf("coins")
            val formula =
                with(scores.checking) {
                    StoredFormula(source, listOf(StoredReference(TextSpan(at, at + 5), coins))).checkChanges(setOf(coins))
                }
            formula.problems shouldBe emptyList()
            val drawn =
                (1..32).map { run ->
                    val ledger = WriteEvaluation(emptyMap(), WriteRun("write:$run", Instant.EPOCH))
                    val write =
                        object : GuardedWrite {
                            override fun GuardedTransaction.run() {
                                before.forEach { (owner, amount) -> set(place(owner), amount) }
                                formula.applyChanges(this, rows, { scores.evaluating }, emptyMap(), evaluationSite)
                            }
                        }
                    ledger.evaluate(write).refusal shouldBe null
                    val changed = before.keys.single { ledger.read(place(it)) != before[it] }
                    ledger.read(place(changed)) shouldBe after(before.getValue(changed))
                    changed
                }
            drawn.toSet() shouldBe before.keys
        }
    }

    test("guard discovery follows a branch even when its condition currently fails") {
        checked("if (coins > 100) require(false, \"Closed\")").guarded shouldBe true
        checked("coins += 1").guarded shouldBe false
    }

    test("changes keep every let of their top level, which may be missing once an else can have ended them") {
        fun kept(source: String) = checked(source).also { it.problems shouldBe emptyList() }.formula.kept()

        kept("let before = coins\nif (before > 3) { let inner = 1\ncoins += inner }\nlet after = coins") shouldBe
            mapOf("before" to int, "after" to int)
        kept("let some = [3].randomOrNull() else coins += 1\nlet after = coins") shouldBe
            mapOf("some" to nullable(int), "after" to nullable(int))
        // An entry whose changes are refused goes on through no link that reads this.
        kept("let some = [3].randomOrNull() else require(false, \"None\")") shouldBe mapOf("some" to int)
        keptNames("let (gold, _) = split(100)\nlet after = gold\nif (true) { let inner = 1 }\ncoins += 1") shouldBe setOf("gold", "after")
    }

    test("a change cannot assign a local name or a value of the wrong type") {
        checked("let total = 5\ntotal = 0").problems.any { it.code == "formula_not_writable" } shouldBe true
        checked("coins = \"many\"").problems.any { it.code == "formula_type_mismatch" } shouldBe true
    }

    test("a change cannot read a live value, which only a running engine has") {
        val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = int.toTemplate())
        val pulse =
            FormulaFunction("pulse", emptyList(), signature, emptySet(), FunctionReads(LiveRead())) { error("Checking runs nothing.") }
        val engine =
            object : FormulaEnvironment by world.checking {
                override fun functions(name: String) = if (name == "pulse") listOf(pulse) else world.checking.functions(name)
            }

        val source = StoredFormula("coins = pulse", listOf(StoredReference(TextSpan(0, 5), coins)))
        val problems = with(engine) { source.checkChanges(setOf(coins)) }.problems

        problems.map { it.code } shouldBe listOf("formula_live_in_changes")
    }
}
