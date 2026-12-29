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
import com.typewritermc.formula.testing.listType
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

/** What a variable reads with its keys, which are parameters in order: the value before a dot is always the first. */
val KeyedReadsTest by testSuite {
    val kept =
        listOf(
            WorldResource("coins", int, keys = mapOf("protagonist" to player)),
            WorldResource("rank", string, keys = mapOf("guild" to item, "protagonist" to player)),
            WorldResource("friendship", int, keys = mapOf("from" to player, "to" to player)),
            WorldResource("everyone", int, keys = emptyMap()),
            WorldResource("title", nullable(string), keys = mapOf("guild" to item, "protagonist" to player)),
            WorldResource("members", function("club" to item, result = listType(player))),
            WorldResource("ranked", function("club" to item, "least" to int, result = listType(player))),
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

    test("a call gives the keys in order, a dot gives the first, and a key left out comes from where the formula runs") {
        val people = arrayOf("alice" to player, "bob" to player, "guild" to item, "protagonist" to player)

        fun keys(
            source: String,
            result: TypeUse = int,
        ): Map<String, String> {
            val checked = reading(source, *people, result = result)
            checked shouldAnswer type(result)
            checked.reads.stored shouldBe true
            return (checked.tree as ResourceRead).keys.mapValues { (_, key) -> (key as LocalRead).name }
        }

        keys("coins(alice)") shouldBe mapOf("protagonist" to "alice")
        keys("coins()") shouldBe mapOf("protagonist" to "protagonist")
        keys("coins(protagonist = bob)") shouldBe mapOf("protagonist" to "bob")
        for (source in listOf("rank(guild, alice)", "guild.rank(alice)", "rank(protagonist = alice)", "guild.rank(protagonist = alice)")) {
            keys(source, string) shouldBe mapOf("guild" to "guild", "protagonist" to "alice")
        }
        for (source in listOf("guild.rank", "guild.rank()", "rank(guild)")) {
            keys(source, string) shouldBe mapOf("guild" to "guild", "protagonist" to "protagonist")
        }
        for (source in listOf("friendship(alice, bob)", "alice.friendship(bob)")) {
            keys(source) shouldBe mapOf("from" to "alice", "to" to "bob")
        }
        reading("alice.friendship", "alice" to player, "to" to player) shouldAnswer type(int)
        reading("alice.friendship", "alice" to player) shouldAnswer problem("formula_context_unfillable", at = 6..16)
        reading("coins(alice) + 1", "alice" to player) shouldAnswer type(int)
    }

    test("a key left out is what is nearest by its name, however the variable is written") {
        val people = arrayOf("alice" to player, "protagonist" to player)
        for (coins in listOf("coins", "coins()")) {
            val nearer = reading("let protagonist = alice\n$coins", *people)
            nearer shouldAnswer type(int)
            val read = (nearer.tree as Block).result as ResourceRead
            read.keys.mapValues { (_, key) -> (key as LocalRead).name } shouldBe mapOf("protagonist" to "protagonist")
            reading("let protagonist = 3\n$coins", *people) shouldAnswer problem("formula_context_unfillable")
        }
    }

    test("a value before the dot that is not the first key is an error that shows what to write") {
        val people = arrayOf("alice" to player, "guild" to item, "protagonist" to player)

        fun message(source: String): String {
            val checked = reading(source, *people, result = string)
            checked shouldAnswer problem("formula_key_mismatch", at = 6..10)
            return checked.problems.single().message
        }
        for (source in listOf("alice.rank", "alice.rank()", "alice.rank(guild)")) {
            message(source) shouldBe
                "The dot gives `rank` its first key, `guild`, and this is a Player. Write `rank(guild, alice)`"
        }
    }

    test("a dot also gives the first parameter of the function a Definition gives") {
        val people = arrayOf("club" to item, "maybe" to nullable(item), "alice" to player)
        val members = listType(player)
        for (source in listOf("members(club)", "club.members", "club.members()")) {
            reading(source, *people, result = members) shouldAnswer type(members)
        }
        reading("maybe?.members", *people, result = nullable(members)) shouldAnswer type(nullable(members))
        reading("maybe.members", *people, result = members) shouldAnswer problem("formula_nullable_read")
        reading("club.ranked(3)", *people, result = members) shouldAnswer type(members)
        reading("club.ranked", *people, result = members) shouldAnswer problem("formula_missing_argument")
        reading("alice.members", *people, result = members) shouldAnswer problem("formula_unknown_member", at = 6..13)
        val swapped = reading("least.ranked(club)", *people, "least" to int, result = members)
        swapped shouldAnswer problem("formula_key_mismatch", at = 6..12)
        swapped.problems.single().message shouldBe
            "The dot gives `ranked` its first key, `club`, and this is a Int. Write `ranked(club, least)`"
    }

    test("a call of a variable refuses what is no key of it") {
        val people = arrayOf("alice" to player, "guild" to item, "protagonist" to player)
        reading("coins(guild)", *people) shouldAnswer problem("formula_type_mismatch", at = 6..11)
        reading("coins(alice, guild)", *people) shouldAnswer problem("formula_too_many_arguments", at = 13..18)
        reading("coins(guild = guild)", *people) shouldAnswer problem("formula_unknown_parameter", at = 6..11)
        reading("alice.coins(protagonist = alice)", *people) shouldAnswer problem("formula_unknown_parameter")
        reading("everyone(alice)", *people) shouldAnswer problem("formula_too_many_arguments", at = 9..14)
        reading("rank(alice)", *people, result = string) shouldAnswer problem("formula_type_mismatch", at = 5..10)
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
        reading("killer?.friendship(bob) ?: 0", "killer" to nullable(player), "bob" to player) shouldAnswer type(int)
        reading("killer.friendship(bob)", "killer" to nullable(player), "bob" to player) shouldAnswer problem("formula_nullable_read")
        reading("coins(killer)", "killer" to nullable(player)) shouldAnswer problem("formula_type_mismatch")
    }

    test("what a condition finds out about a value holds however its keys are written") {
        val people = arrayOf("alice" to player, "bob" to player, "guild" to item, "maybe" to nullable(item))

        fun known(
            condition: String,
            read: String,
        ) = reading("if ($condition) $read else \"none\"", *people, result = string)

        val spellings =
            listOf("title(guild, alice)", "guild.title(alice)", "guild?.title(alice)", "title(protagonist = alice, guild = guild)")
        for (asked in spellings) {
            for (read in spellings) known("$asked != null", read) shouldAnswer type(string)
            known("$asked != null", "guild.title(bob)") shouldAnswer problem("formula_type_mismatch")
        }
        known("maybe?.title(alice) != null", "maybe?.title(alice)") shouldAnswer type(string)
        known("maybe != null && title(maybe, alice) != null", "maybe.title(alice)") shouldAnswer type(string)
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

    test("a value a variable is not kept for has no such member") {
        reading("guild.coins", "guild" to item) shouldAnswer problem("formula_unknown_member", at = 6..11)
        reading("victim.everyone", "victim" to player) shouldAnswer problem("formula_unknown_member")
    }
}
