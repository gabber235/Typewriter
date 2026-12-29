package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.bind
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.energyId
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.joined
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.npc
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.player
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.string
import com.typewritermc.formula.testing.type
import com.typewritermc.formula.testing.typeOfTypes
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.TypeUse

/** What names mean behind the name of an imported book, as in `party.coins`. */
val BookNamesTest by testSuite {
    fun held(
        book: String,
        name: String,
        naming: TypeUse,
    ) = WorldResource(name, naming, id = ResourceId("$book/$name"))

    val books =
        mapOf(
            "party" to
                listOf(
                    held("party", "coins", int),
                    held("party", "level", string),
                    held("party", "maybe", nullable(int)),
                    held("party", "grant", function("amount" to int, result = int)),
                    WorldResource("Power", typeOfTypes, typeValue = energyId.use(), id = ResourceId("party/Power")),
                ),
            "Dragon Quest" to listOf(held("dragon", "coins", int), held("dragon", "stage", int)),
            "smith" to listOf(held("smith", "coins", int)),
        )
    val world = CheckerWorld(books = books)

    fun meant(
        source: String,
        expected: TypeUse?,
    ) = bind(source, expected, world).references.map { it.at to it.target?.value }

    test("a name behind the name of its book is one reference to it, over the whole of what is written") {
        meant("1 + party.coins", int) shouldBe listOf(TextSpan(4, 15) to "party/coins")
        meant("`Dragon Quest`.stage", int) shouldBe listOf(TextSpan(0, 20) to "dragon/stage")
        check("1 + party.coins", int, world) shouldAnswer type(int)
    }

    test("a name behind its book reaches past an own name that hides it") {
        check("level", int, world) shouldAnswer type(int)
        check("party.level", string, world) shouldAnswer type(string)
    }

    test("a function and a type behind their book are used as any other") {
        check("party.grant(3)", int, world) shouldAnswer type(int)
        check("party.Power(amount = 3)", null, world) shouldAnswer type(energyId.use())
        check("party.maybe is party.Power", boolean, world).problems.map { it.code } shouldNotContain "formula_unknown_type"
    }

    test("what is known of a name behind its book holds where a condition says so") {
        check("if (party.maybe is Int) party.maybe + 1 else 0", int, world) shouldAnswer type(int)
        check("when (party.maybe) {\nis Int -> party.maybe + 1\nelse -> 0\n}", int, world) shouldAnswer type(int)
    }

    test("a name two books have is an error that writes out both ways to say which") {
        val checked = check("coins", int, world)

        checked shouldAnswer problem("formula_ambiguous_name", at = 0..5)
        checked.problems.single().message.let {
            it shouldContain "`party.coins`"
            it shouldContain "`` `Dragon Quest`.coins ``"
        }
        check("party.coins", int, world) shouldAnswer type(int)
    }

    test("a book has no name it does not hold, and only imported books are known") {
        check("party.nothing", int, world) shouldAnswer problem("formula_unknown_name", at = 0..13)
        check("guild.coins", int, world) shouldAnswer problem("formula_unknown_name", at = 0..5)
    }

    test("anything else of that name wins from a book, until the name is saved") {
        meant("smith.coins", int).map { it.second } shouldBe listOf("smith")
        val local = check("let party = smith\nparty.name", string, world)
        local shouldAnswer type(string)
        local.names.none { it.book != null } shouldBe true

        val saved = StoredFormula("smith.coins", listOf(StoredReference(TextSpan(0, 11), ResourceId("smith/coins"))))
        with(world) { checkFormula(saved, emptyList(), emptyList(), int) } shouldAnswer type(int)
    }

    test("a deleted name behind its book stays silent and offers what the book has under it now") {
        val emptied = StoredFormula("party.coins", listOf(StoredReference(TextSpan(0, 11), null)))
        val checked = with(world) { checkFormula(emptied, emptyList(), emptyList(), int) }

        checked.problems.shouldBeEmpty()
        checked.names.single().candidates shouldBe listOf(ResourceId("party/coins"))
    }

    val variables =
        listOf(
            held("party", "coins", int).copy(keys = mapOf("protagonist" to player)),
            held("party", "Clan", item).copy(keys = mapOf("name" to string), fields = mapOf("points" to int)),
            held("party", "rank", string).copy(keys = mapOf("guild" to item, "protagonist" to player)),
            held("party", "clan", nullable(item)).copy(keys = mapOf("protagonist" to player), row = joined),
        )
    val twins = listOf(held("smith", "coins", int).copy(keys = mapOf("protagonist" to player)))
    val keeping = CheckerWorld(books = mapOf("party" to variables, "forge" to twins, "name" to listOf(held("name", "length", int))))
    val people = listOf("victim" to player, "protagonist" to player)

    fun reading(
        source: String,
        result: TypeUse = int,
        context: List<Pair<String, TypeUse>> = people,
    ) = check(source, function(context = context, result = result), keeping)

    test("a variable behind its book is read alone, for someone, by its fields and row by row") {
        for (source in listOf("party.coins", "party.coins(victim)", "party.Clan(\"Red\").points", "party.clan?.points ?: 0")) {
            reading(source) shouldAnswer type(int)
        }
        reading("if (party.clan != null) party.clan.points else 0") shouldAnswer type(int)
        reading("let of(it: party.Clan): Int = it.points\nof(party.Clan(\"Red\"))") shouldAnswer type(int)
        reading("party.clan.all", listType(joined)) shouldAnswer type(listType(joined))
    }

    test("a dot reads a variable of an imported book, and says how to write one that two of them have") {
        reading("party.Clan(\"Red\").rank(victim)", string) shouldAnswer type(string)
        reading("victim.coins").problems.single().message shouldContain "`forge.coins(victim)` or `party.coins(victim)`"
    }

    test("a change writes a variable behind its book, also one its own conditions rest on, and drops what it holds") {
        fun changing(source: String): CheckedChanges {
            val context = people.map { (name, type) -> FunctionParameterUse(name = name, type = type) }
            var bound = StoredFormula(source)
            while (true) {
                val checked = with(keeping) { bound.checkChanges(variables.mapTo(mutableSetOf()) { it.id }, context) }
                val found =
                    checked.formula.names
                        .filter { it.meaning == NameMeaning.Unknown }
                        .mapNotNull { it.binding }
                if (found.isEmpty()) return checked
                bound = bound.copy(references = bound.references + found)
            }
        }

        val written = changing("party.coins += 1\nparty.coins(victim) = 5\nparty.Clan(\"Red\").points = 2\nparty.clan?.drop()")
        written.problems.shouldBeEmpty()
        written.writes shouldContainAll setOf(ResourceId("party/coins"), ResourceId("party/Clan"))
        val emptied = changing("if (party.clan != null) {\n  party.clan = null\n  party.clan.points += 5\n}")
        emptied.problems.map { it.code } shouldContain "formula_nullable_read"
    }

    test("a field of the event wins from a book, and a name behind a book is never a field of the event") {
        val event = listOf("event" to npc)
        reading("name.length", context = event).names.none { it.book != null } shouldBe true
        check("party.name", function(context = event, result = string), keeping) shouldAnswer
            problem("formula_unknown_name", at = 0..10)
    }

    fun labels(marked: String): List<String> {
        val caret = marked.indexOf('|')
        val point = checkNotNull(caretPoint(marked.removeRange(caret, caret + 1), caret))
        return with(world) {
            bind(point.source, null, world).completions(point, emptyList(), emptyList(), null).map { it.insert }
        }
    }

    test("a book is offered by name, and behind it what it holds") {
        labels("par|") shouldContain "party"
        labels("Drag|") shouldContain "`Dragon Quest`"
        labels("party.|").shouldContainAll("coins", "level", "grant", "Power")
        labels("party.co|") shouldBe listOf("coins")
        labels("smi|") shouldNotContain "smith.coins"
    }

    test("a name two books have is offered behind each") {
        labels("coi|").shouldContainAll("party.coins", "`Dragon Quest`.coins")
        labels("coi|") shouldNotContain "coins"
    }
}
