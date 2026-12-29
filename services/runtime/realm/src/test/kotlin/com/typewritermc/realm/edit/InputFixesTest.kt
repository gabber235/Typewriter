package com.typewritermc.realm.edit

import com.typewritermc.engine.events.linkTo
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.formula.InputsOf
import com.typewritermc.realm.formula.ask
import com.typewritermc.realm.formula.chain
import com.typewritermc.realm.formula.chainCatalog
import com.typewritermc.realm.formula.happening
import com.typewritermc.realm.formula.reading
import com.typewritermc.realm.formula.step
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.conflictingFacts
import com.typewritermc.realm.testing.displayOf
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.storedSource
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.types.nullable
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.kernel.v1.resource_id.ResourceId

/** The fix for a value only some ways bring: an input where they come together, filled in by the links that have it. */
val InputFixesTest by testSuite {
    test("an entry where ways come together asks for the value, the link that has it fills it in and the other one waits") {
        val content =
            chain("fix-joined") {
                val reward = step("reward", condition = reading("start.amount > 5 and amount < 10"))
                val gate = step("gate", next = listOf(linkTo(reward)))
                val start = step("start", inputs = mapOf("amount" to intUse), next = listOf(linkTo(gate)))
                val shortcut = step("shortcut", next = listOf(linkTo(gate)))
                mapOf("start" to start, "shortcut" to shortcut, "gate" to gate, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val gate = entries.getValue("gate")
            val shortcut = entries.getValue("shortcut")
            val reward = entries.getValue("reward")
            errorCodesOn(reward) shouldBe listOf("formula_output_sometimes", "formula_output_sometimes")

            val fix = fixesOf(reward).single()

            fix.name shouldBe "amount"
            fix.asked shouldBe listOf(gate)
            fix.waiting.map { it.resource } shouldBe listOf(shortcut)
            fix.text shouldBe "amount > 5 and amount < 10"
            commit(fix.edit).shouldBeCommitted()

            errorCodesOn(reward) shouldBe emptyList()
            displayOf(reward) shouldBe fix.text
            fillingOf(entries.getValue("start")) shouldBe listOf("amount")
            errorsOn(shortcut).map { it.code to it.message } shouldBe
                listOf("link_input_missing" to "`gate` needs `amount` (Int), which this link does not fill in.")
            fixesOf(reward).shouldBeEmpty()
        }
    }

    test("a field of an event goes on as an input of its own, also for a variable that takes its key from it") {
        val content =
            chain("fix-event", variables = listOf("coins")) {
                val reward = step("reward", condition = reading("coins > 5 and start.event.protagonist != null"))
                val gate = step("gate", next = listOf(linkTo(reward)))
                val start = happening("start", next = listOf(linkTo(gate)))
                val other = happening("other", next = listOf(linkTo(gate)))
                mapOf("start" to start, "other" to other, "gate" to gate, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val reward = entries.getValue("reward")

            val fix = fixesOf(reward).single()

            fix.asked shouldBe listOf(entries.getValue("gate"))
            fix.waiting.map { it.resource } shouldBe listOf(entries.getValue("other"))
            fix.text shouldBe "coins > 5 and protagonist != null"
            commit(fix.edit).shouldBeCommitted()
            errorCodesOn(reward) shouldBe emptyList()
            errorCodesOn(entries.getValue("start")) shouldBe emptyList()
        }
    }

    test("a let of changes that only some ways pass goes on as an input of the type those changes give it") {
        val content =
            chain("fix-let", variables = listOf("coins")) {
                val reward = step("reward", condition = reading("pay.before > 5"))
                val gate = step("gate", next = listOf(linkTo(reward)))
                val pay = step("pay", next = listOf(linkTo(gate)), changes = "let before = coins\ncoins += 1")
                val start = happening("start", next = listOf(linkTo(pay), linkTo(gate)))
                mapOf("start" to start, "pay" to pay, "gate" to gate, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val gate = entries.getValue("gate")
            val reward = entries.getValue("reward")

            val fix = fixesOf(reward).single()

            fix.asked shouldBe listOf(gate)
            fix.waiting.map { it.resource } shouldBe listOf(entries.getValue("start"))
            commit(fix.edit).shouldBeCommitted()
            readNow(InputsOf(gate)).map { it.name to it.type } shouldBe listOf("before" to intUse)
            fillingOf(entries.getValue("pay")).toSet() shouldBe setOf("let before = coins\ncoins += 1", "before")
            errorCodesOn(reward) shouldBe emptyList()
            errorCodesOn(entries.getValue("pay")) shouldBe emptyList()
        }
    }

    test("a value passes every place where ways come together, under a name that is free there") {
        val content =
            chain("fix-further") {
                val reward = step("reward", condition = reading("start.amount > 5"))
                val second = step("second", inputs = mapOf("amount" to textUse), next = listOf(linkTo(reward)))
                val first = step("first", next = listOf(linkTo(second)))
                val start = step("start", inputs = mapOf("amount" to intUse), next = listOf(linkTo(first)))
                val left = step("left", next = listOf(linkTo(first)))
                val right = step("right", next = listOf(linkTo(second)))
                mapOf("start" to start, "left" to left, "right" to right, "first" to first, "second" to second, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val reward = entries.getValue("reward")

            val fix = fixesOf(reward).single()

            fix.name shouldBe "amount2"
            fix.asked.toSet() shouldBe setOf(entries.getValue("first"), entries.getValue("second"))
            fix.waiting.map { it.resource }.toSet() shouldBe setOf(entries.getValue("left"), entries.getValue("right"))
            commit(fix.edit).shouldBeCommitted()
            errorCodesOn(reward) shouldBe emptyList()
            fillingOf(entries.getValue("first")) shouldBe listOf("amount2")
        }
    }

    test("a fix that would ask again for what another one asked for meanwhile is refused, and the next one only reads that") {
        val content =
            chain("fix-twice") {
                val reward = step("reward", condition = reading("start.amount > 5"))
                val thank = step("thank", condition = reading("start.amount > 7"))
                val gate = step("gate", next = listOf(linkTo(reward), linkTo(thank)))
                val start = step("start", inputs = mapOf("amount" to intUse), next = listOf(linkTo(gate)))
                val shortcut = step("shortcut", next = listOf(linkTo(gate)))
                mapOf("start" to start, "shortcut" to shortcut, "gate" to gate, "reward" to reward, "thank" to thank)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val gate = entries.getValue("gate")
            val thank = entries.getValue("thank")
            val fixes = listOf(entries.getValue("reward"), thank).map { fixesOf(it).single() }
            fixes.map { it.asked } shouldBe List(2) { listOf(gate) }

            commit(fixes.first().edit).shouldBeCommitted()
            commit(fixes.last().edit).conflictingFacts()

            readNow(InputsOf(gate)).map { it.name } shouldBe listOf("amount")
            val again = fixesOf(thank).single()
            again.asked.shouldBeEmpty()
            commit(again.edit).shouldBeCommitted()
            errorCodesOn(thank) shouldBe emptyList()
        }
    }

    test("a value that may be empty waits for nobody, and an entry that asks for it already is only read") {
        val content =
            chain("fix-lenient") {
                val gate = step("gate", inputs = mapOf("note" to textUse.nullable()))
                val reward = step("reward", condition = reading("start.note == null"))
                val join = step("join", next = listOf(linkTo(reward)))
                val start = step("start", inputs = mapOf("note" to textUse.nullable()), next = listOf(linkTo(join)))
                val shortcut = step("shortcut", next = listOf(linkTo(join)))
                mapOf("gate" to gate, "start" to start, "shortcut" to shortcut, "join" to join, "reward" to reward)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val join = entries.getValue("join")
            val reward = entries.getValue("reward")
            fixesOf(reward).single().waiting.shouldBeEmpty()

            commit(ask(join, "note" to textUse.nullable())).shouldBeCommitted()
            settle()

            val fix = fixesOf(reward).single()
            fix.asked.shouldBeEmpty()
            commit(fix.edit).shouldBeCommitted()
            errorCodesOn(reward) shouldBe emptyList()
            storedSource(reward) shouldBe "note == null"
        }
    }
}

private fun RealmFixture.fixesOf(entry: ResourceId): List<InputFix> =
    views.capture().use { lease ->
        val saved = readNow(FormulasOf(entry)).single()
        checkNotNull(lease.root.inputFixes(saved.at, displayOf(entry), saved.formula))
    }

/** The formulas [entry] fills in the inputs of the entries behind it with. */
private fun RealmFixture.fillingOf(entry: ResourceId): List<String> = readNow(FormulasOf(entry)).map { it.formula.source }
