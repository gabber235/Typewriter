package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.npc
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.refType
import com.typewritermc.formula.testing.reward
import com.typewritermc.formula.testing.shop
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.smithType
import com.typewritermc.formula.testing.string
import com.typewritermc.formula.testing.type
import com.typewritermc.identity.IdDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.TypeUse

/** What names mean when the entries before a formula gave the chain something. */
val FormulaOutputsTest by testSuite {
    val chat = ResourceId("chat")
    val crossing = ResourceId("crossing")
    val guard = ResourceId("guard")

    fun output(
        producer: ResourceId,
        name: String,
        type: TypeUse,
        always: Boolean = true,
    ) = FormulaOutput(OutputName(producer, name), type, always)

    fun passing(vararg outputs: FormulaOutput): FormulaEnvironment {
        val entries = listOf(chat, crossing, guard).map { WorldResource(it.value, refType(smithType), id = it) }
        return object : FormulaEnvironment by CheckerWorld(checkerResources + entries) {
            override fun outputs(): List<FormulaOutput> = outputs.toList()
        }
    }

    val event = output(chat, "event", reward)
    val refusal = output(crossing, "refusal", item, always = false)
    val world = passing(event, refusal)

    test("an output reads by its name, after the entry that gives it, and by a field of it") {
        listOf("event.gold", "chat.event.gold", "gold", "chat.gold").forEach { source ->
            val checked = check(source, int, world)
            checked shouldAnswer type(int)
            checked.reads.outputs shouldBe setOf(event)
            checked.reads.context shouldBe setOf(event.slot.name)
        }
    }

    test("an output that only some ways bring along is a problem, however it is written, and has its own type") {
        listOf("refusal.is_ok" to 0..7, "crossing.refusal.is_ok" to 9..16, "is_ok" to 0..5).forEach { (source, at) ->
            withClue(source) { check(source, boolean, world) shouldAnswer problem("formula_output_sometimes", at = at) }
        }
    }

    test("an output that may be empty is there on every way, and is read as what may be null") {
        val empty = passing(output(crossing, "refusal", nullable(item)))

        check("crossing.refusal?.is_ok", nullable(boolean), empty) shouldAnswer type(nullable(boolean))
        check("is_ok", nullable(boolean), empty) shouldAnswer type(nullable(boolean))
        check("is_ok", boolean, empty) shouldAnswer problem("formula_type_mismatch")
        check("crossing.refusal.is_ok", boolean, empty) shouldAnswer problem("formula_nullable_read")
    }

    test("what was dropped on every way is gone, and what some way dropped may be empty, unless it starts again") {
        val things =
            listOf(
                WorldResource("Party", npc, keys = mapOf("id" to IdDefinition.id.use()), fields = mapOf("bank" to int)),
                WorldResource("stats", shop, keys = mapOf("title" to string), fields = mapOf("kills" to int)),
                WorldResource("Disband", refType(smithType), id = guard),
            )

        fun after(
            name: String,
            type: TypeUse,
            certain: Boolean,
        ) = object : FormulaEnvironment by CheckerWorld(checkerResources + things) {
            override fun outputs() = listOf(output(chat, name, type).copy(loss = OutputLoss(setOf(guard), certain)))
        }
        val gone = check("club.bank", int, after("club", npc, certain = true))
        gone shouldAnswer problem("formula_dropped", at = 0..4)
        gone.problems.single().message shouldBe "`club` was dropped in `Disband`"
        val nameless =
            object : FormulaEnvironment by after("club", npc, certain = true) {
                override fun nameOf(id: ResourceId): String? = null
            }
        check("club.bank", int, nameless).problems.single().message shouldBe "`club` was dropped in an entry without a name"
        val perhaps = after("club", npc, certain = false)
        check("club.bank", int, perhaps) shouldAnswer problem("formula_nullable_read")
        check("club?.bank ?: 0", int, perhaps) shouldAnswer type(int)
        check("mine.kills", int, after("mine", shop, certain = true)) shouldAnswer type(int)
    }

    test("a name two entries give has to say which entry it means") {
        val twice = passing(event, output(guard, "event", reward))

        check("event.gold", int, twice) shouldAnswer problem("formula_ambiguous_name", at = 0..5)
        check("gold", int, twice) shouldAnswer problem("formula_ambiguous_name")
        check("guard.event.gold", int, twice).reads.outputs.map { it.name.producer } shouldBe listOf(guard)
    }

    test("a name both an entry gives and scope has is ambiguous, and a context value of that name wins from both") {
        val both = passing(output(chat, "flag", boolean))

        check("flag", boolean, both) shouldAnswer problem("formula_ambiguous_name")
        val local = check("flag", function(context = listOf("flag" to int), result = int), both)
        local shouldAnswer type(int)
        local.reads.outputs shouldBe emptySet()
    }

    test("a field of the entry itself wins from one of its output, which the output's name still reaches") {
        val named = passing(output(chat, "event", npc))

        check("chat.name", string, named).reads.outputs shouldBe emptySet()
        val explicit = check("chat.event.name", string, named)
        explicit shouldAnswer type(string)
        explicit.reads.outputs.map { it.name } shouldBe listOf(OutputName(chat, "event"))
    }

    test("a saved name keeps its producer when another entry gives the same, and is a problem once nothing brings it") {
        val stored = StoredFormula("event.gold", listOf(StoredReference(TextSpan(0, 5), chat, "event")))

        fun checked(world: FormulaEnvironment) = with(world) { checkFormula(stored, emptyList(), emptyList(), int) }

        checked(passing(event, output(guard, "event", reward))).reads.outputs shouldBe setOf(event)
        val gone = checked(passing())
        gone shouldAnswer problem("formula_output_unavailable", at = 0..5)
        gone.names.single().meaning shouldBe NameMeaning.Output(OutputName(chat, "event"))
    }

    test("an output with two types is a problem wherever it is named, and its fields are found nowhere") {
        val conflicting = passing(event.copy(others = listOf(npc)))

        check("event.gold", int, conflicting) shouldAnswer problem("formula_output_conflict", at = 0..5)
        check("chat.event.gold", int, conflicting) shouldAnswer problem("formula_output_conflict", at = 5..10)
        check("gold", int, conflicting) shouldAnswer problem("formula_unknown_name")
        check("chat.event.gold", int, conflicting).reads.outputs shouldBe emptySet()
    }

    test("an output its entry declares but no chain brings here is unavailable, not an unknown member") {
        val unlinked =
            object : FormulaEnvironment by passing() {
                override fun outputNames(producer: ResourceId): Set<String> = if (producer == chat) setOf("event") else emptySet()
            }

        check("chat.event.gold", int, unlinked) shouldAnswer problem("formula_output_unavailable", at = 5..10)
        check("guard.event.gold", int, unlinked) shouldAnswer problem("formula_unknown_member")
        check("chat.name", string, unlinked) shouldAnswer type(string)
    }

    test("an output that is a function is called by its name and after its entry, and given where a function is wanted") {
        val price = output(chat, "price", function("level" to int, result = int))
        val giving = passing(price, output(chat, "roll", function(result = int)))

        listOf("price(3)", "chat.price(3)", "chat.roll", "chat.roll()", "roll").forEach { source ->
            withClue(source) { check(source, int, giving) shouldAnswer type(int) }
        }
        check("let f: (level: Int) -> Int = chat.price\nf(3)", int, giving) shouldAnswer type(int)
        check("chat.price(3)", int, giving).reads.outputs shouldBe setOf(price)
        check("chat.price(true)", int, giving) shouldAnswer problem("formula_type_mismatch")
        check("chat.event(3)", int, world) shouldAnswer problem("formula_not_callable")
    }

    test("an output that may hold no function is called through a safe read") {
        val empty = passing(output(chat, "price", nullable(function("level" to int, result = int))))

        check("chat.price(3)", int, empty) shouldAnswer problem("formula_nullable_read", at = 5..10)
        check("price(3)", int, empty) shouldAnswer problem("formula_nullable_read", at = 0..5)
        check("chat?.price(3)", nullable(int), empty) shouldAnswer type(nullable(int))
    }

    test("a function in a field of what may be null is called through a safe read") {
        val empty = passing(output(chat, "shop", nullable(shop)))

        check("chat.shop.price(3)", int, empty) shouldAnswer problem("formula_nullable_read", at = 5..9)
        check("chat.shop?.price(3)", nullable(int), empty) shouldAnswer type(nullable(int))
        check("chat.shop.price(3)", int, passing(output(chat, "shop", shop))) shouldAnswer type(int)
    }

    test("an output reads in the holes of a text, and no type is ever named by one") {
        val named = passing(event, output(guard, "visitor", npc))

        listOf("\"\$gold\"", "\"You found \${event.gold}\"", "\"\${chat.gold} for \${visitor.name}\"").forEach { source ->
            withClue(source) { check(source, string, named) shouldAnswer type(string) }
        }
        check("\"\${event.gold}\"", string, named).reads.outputs shouldBe setOf(event)
        check("let x: event = 1\n1", int, named) shouldAnswer problem("formula_unknown_type")
    }

    test("the slot of an output says which output it holds, and no parameter is mistaken for one") {
        listOf(OutputName(chat, "event"), OutputName(ResourceId("a:1:b"), "od:d")).forEach { OutputName.of(it.slot) shouldBe it }
        OutputName.of("protagonist") shouldBe null
    }
}
