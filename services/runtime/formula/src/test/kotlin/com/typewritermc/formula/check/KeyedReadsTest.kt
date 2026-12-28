package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.bind
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.npc
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.player
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.string
import com.typewritermc.formula.testing.type
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.TypeUse

/** What a variable reads after the dot of a value, which is then the one of its keys that value fits. */
val KeyedReadsTest by testSuite {
    val kept =
        listOf(
            WorldResource("coins", int, keys = mapOf("protagonist" to player)),
            WorldResource("rank", string, keys = mapOf("guild" to item, "protagonist" to player)),
            WorldResource("friendship", int, keys = mapOf("from" to player, "to" to player)),
            WorldResource("everyone", int, keys = emptyMap()),
        )
    val world = CheckerWorld(checkerResources + kept)

    fun reading(
        source: String,
        vararg context: Pair<String, TypeUse>,
        result: TypeUse = int,
    ) = check(source, function(context = context.toList(), result = result), world)

    test("a variable after the dot of a value is what is kept for that value, whoever the formula runs for") {
        val both = reading("victim.coins + coins", "victim" to player, "protagonist" to player)
        both shouldAnswer type(int)
        both.reads.context shouldBe setOf("victim", "protagonist")

        val other = reading("victim.coins", "victim" to player)
        other shouldAnswer type(int)
        other.reads.context shouldBe setOf("victim")
        other.reads.stored shouldBe true

        reading("coins", "victim" to player) shouldAnswer problem("formula_context_unfillable")
    }

    test("the keys the value does not say still come from where the formula runs") {
        reading("victim.rank", "victim" to player, "guild" to item, result = string).reads.context shouldBe setOf("victim", "guild")
        reading("guild.rank", "victim" to player, "guild" to item, result = string) shouldAnswer
            problem("formula_context_unfillable", at = 6..10)
    }

    test("a key is also what a chain brings along by its name, and the formula keeps that when something nearer takes the name") {
        val kills = WorldResource("kills", int, keys = mapOf("name" to string))
        val chat = ResourceId("chat")
        val gate = ResourceId("gate")
        val event = FormulaOutput(OutputName(chat, "event"), npc, always = true)
        val input = FormulaOutput(OutputName(gate, "item-1"), string, always = true, called = "name", isInput = true)

        fun passing(vararg outputs: FormulaOutput): FormulaEnvironment =
            object : FormulaEnvironment by CheckerWorld(checkerResources + kills) {
                override fun outputs(): List<FormulaOutput> = outputs.toList()
            }

        val written = bind("kills", int, passing(event))
        written.references shouldBe
            listOf(StoredReference(TextSpan(0, 5), kills.id), StoredReference(TextSpan(0, 5), chat, "event", key = "name"))
        val later = with(passing(event, input)) { checkFormula(written, emptyList(), emptyList(), int) }
        later.problems shouldBe emptyList()
        later.reads.outputs shouldBe setOf(event)
        check("kills", int, passing(event, input)).reads.outputs shouldBe setOf(input)

        check("kills", int, passing()) shouldAnswer problem("formula_context_unfillable")
        check("kills", int, passing(event.copy(always = false))) shouldAnswer problem("formula_output_sometimes")
        val other = event.copy(name = OutputName(gate, "event"))
        check("kills", int, passing(event, other)) shouldAnswer problem("formula_ambiguous_name")
        with(passing(input)) { checkFormula(written, emptyList(), emptyList(), int) } shouldAnswer problem("formula_output_unavailable")
    }

    test("a live value and a function alone are of whom a variable alone is, which the formula keeps") {
        val coins = WorldResource("coins", int, keys = mapOf("protagonist" to player))
        val chat = ResourceId("chat")
        val gate = ResourceId("gate")
        val given = FormulaOutput(OutputName(chat, "protagonist"), player, always = true)
        val filledIn = FormulaOutput(OutputName(gate, "item-1"), player, always = true, called = "protagonist", isInput = true)

        fun passing(vararg outputs: FormulaOutput): FormulaEnvironment =
            object : FormulaEnvironment by CheckerWorld(checkerResources + coins) {
                override fun outputs(): List<FormulaOutput> = outputs.toList()
            }

        for ((source, name) in listOf("coins" to "coins", "pulse" to "pulse", "needsPlayer()" to "needsPlayer", "spot" to "spot")) {
            val written = bind(source, int, passing(given))
            written.references.last() shouldBe StoredReference(TextSpan(0, name.length), chat, "protagonist", key = "protagonist")
            val covered = given.copy(isCovered = true)
            val later = with(passing(covered, filledIn)) { checkFormula(written, emptyList(), emptyList(), int) }
            later.problems shouldBe emptyList()
            later.reads.outputs shouldBe setOf(covered)
            check(source, int, passing(covered, filledIn)).reads.outputs shouldBe setOf(filledIn)
            check(source, int, passing(given.copy(always = false))) shouldAnswer problem("formula_output_sometimes")

            val alone = check(source, int, passing()).problems.single()
            alone.code shouldBe "formula_context_unfillable"
            if (name != "spot") {
                alone.message shouldBe
                    "`$name` needs a `protagonist`, and nothing here gives one. Write whose it is, as in `someone.$name`"
            }
            // Another player nearby is not whom it is of, unless that one is called so.
            check(source, function("other" to player, result = int), passing(given)).reads.outputs shouldBe setOf(given)
            val called = check(source, function("protagonist" to player, result = int), passing(given))
            called shouldAnswer type(int)
            called.reads.outputs shouldBe emptySet()
        }
    }

    test("a formula of an entry about an event reads the fields of that event by their own name, as a key too") {
        val kills = WorldResource("kills", int, keys = mapOf("name" to string))
        val named = CheckerWorld(checkerResources + kills)

        check("name", function(context = listOf("event" to npc), result = string), named) shouldAnswer type(string)
        val counted = check("kills", function(context = listOf("event" to npc), result = int), named)
        counted shouldAnswer type(int)
        counted.reads.context shouldBe setOf("event")
    }

    test("the variable of a value that may be null is read as every member of it") {
        reading("killer?.coins ?: 0", "killer" to nullable(player)) shouldAnswer type(int)
        reading("killer.coins", "killer" to nullable(player)) shouldAnswer problem("formula_nullable_read")
    }

    test("a function a value already has keeps its meaning beside a new variable of that name, until the formula is edited") {
        val pulse = WorldResource("pulse", int, keys = mapOf("protagonist" to player))
        val distance = WorldResource("distanceTo", int, keys = mapOf("protagonist" to player))
        val named = CheckerWorld(checkerResources + pulse + distance)
        val running = function(context = listOf("victim" to player), result = int)

        val saved =
            with(
                named,
            ) {
                checkFormula(
                    StoredFormula("victim.pulse"),
                    listOf(FunctionParameterUse(name = "victim", type = player)),
                    emptyList(),
                    int,
                )
            }
        saved.problems shouldBe emptyList()
        saved.reads.providers shouldBe setOf("pulse")
        saved.names.last().meaning shouldBe NameMeaning.Provider

        val edited = check("victim.pulse", running, named)
        edited shouldAnswer type(int)
        edited.reads.providers shouldBe emptySet()
        check("victim.distanceTo", running, named) shouldAnswer type(int)
    }

    test("a value a variable is not kept for has no such member, and one that could be two keys does not say which") {
        reading("guild.coins", "guild" to item) shouldAnswer problem("formula_unknown_member", at = 6..11)
        reading("victim.everyone", "victim" to player) shouldAnswer problem("formula_unknown_member")
        reading("victim.friendship", "victim" to player) shouldAnswer problem("formula_key_ambiguous", at = 7..17)
    }
}
