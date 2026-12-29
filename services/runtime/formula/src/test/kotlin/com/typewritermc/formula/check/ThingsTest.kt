package com.typewritermc.formula.check

import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.bind
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.door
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
import com.typewritermc.identity.IdDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.TypeUse

private val clan = item
private val stats = door
private val party = npc

/** Variables that hold fields: naming one gives the thing, a dot reads one field of it, and a change writes one. */
val ThingsTest by testSuite {
    val kept =
        listOf(
            WorldResource("stats", stats, keys = mapOf("protagonist" to player), fields = mapOf("kills" to int, "rival" to nullable(clan))),
            WorldResource("Clan", clan, keys = mapOf("name" to string), fields = mapOf("points" to int, "leader" to nullable(player))),
            WorldResource("clan", nullable(clan), keys = mapOf("protagonist" to player)),
            WorldResource("coins", int, keys = mapOf("protagonist" to player)),
            WorldResource(
                "Party",
                party,
                keys = mapOf("id" to IdDefinition.id.use(), "title" to string, "clan" to clan),
                fields = mapOf("bank" to int, "motto" to nullable(string)),
            ),
            WorldResource("party", nullable(party), keys = mapOf("protagonist" to player)),
            WorldResource("usual", nullable(party), keys = mapOf("protagonist" to player), computed = true),
        )
    val given =
        listOf(
            WorldResource("champion", nullable(party)),
            WorldResource("reigning", nullable(party), computed = true),
        )
    val world = CheckerWorld(checkerResources + kept + given)
    val people = listOf("alice" to player, "protagonist" to player)

    fun reading(
        source: String,
        result: TypeUse = int,
    ) = check(source, function(context = people, result = result), world)

    fun changing(source: String): CheckedChanges {
        val context = people.map { (name, type) -> FunctionParameterUse(name = name, type = type) }
        val writable = kept.mapTo(mutableSetOf()) { it.id }
        var bound = StoredFormula(source)
        while (true) {
            val checked = with(world) { bound.checkChanges(writable, context) }
            val found =
                checked.formula.names
                    .filter { it.meaning == NameMeaning.Unknown }
                    .mapNotNull { it.binding }
            if (found.isEmpty()) return checked
            bound = bound.copy(references = bound.references + found)
        }
    }

    test("a variable with fields gives the thing, and a dot reads a field or a key of it") {
        reading("alice.stats", stats) shouldAnswer type(stats)
        reading("Clan(\"Red\")", clan) shouldAnswer type(clan)
        for (source in listOf("stats.kills", "alice.stats.kills", "stats(alice).kills", "Clan(\"Red\").points")) {
            val read = reading(source)
            read shouldAnswer type(int)
            read.reads.stored shouldBe true
        }
        reading("Clan(\"Red\").name", string) shouldAnswer type(string)
        reading("stats.protagonist", player) shouldAnswer type(player)
        reading("stats.deaths") shouldAnswer problem("formula_unknown_member", at = 6..12)
    }

    test("a thing that may be missing is read behind a question mark, or once a condition found it") {
        reading("clan.points") shouldAnswer problem("formula_nullable_read")
        reading("clan?.points ?: 0") shouldAnswer type(int)
        reading("if (clan != null) clan.points else 0") shouldAnswer type(int)
        reading("if (stats.rival != null) stats.rival.points else 0") shouldAnswer type(int)
    }

    test("the name of a variable with fields is a type, and that of one value is none") {
        reading("let of(it: Clan): Int = it.points\nof(Clan(\"Red\"))") shouldAnswer type(int)
        reading("let of(it: coins): Int = 1\nof(3)") shouldAnswer problem("formula_not_a_type")
    }

    test("a change writes one field of a thing, wherever that thing comes from") {
        val written = changing("stats.kills += 1\nClan(\"Red\").points = 5\nlet mine = alice.clan\nif (mine != null) mine.points += 1")
        written.problems shouldBe emptyList()
        written.writes shouldBe setOf(ResourceId("stats"), ResourceId("Clan"))
        changing("alice.clan = Clan(\"Red\")").problems shouldBe emptyList()
        changing("stats.rival = null").problems shouldBe emptyList()
    }

    test("a condition of a change tells what is there as long as nothing in that change can take it away") {
        fun told(source: String) = changing(source).problems.map { it.code }
        val open =
            listOf(
                "if (party != null) {\n  alice.party = null\n  party.bank += 5\n}",
                "if (party != null) {\n  Clan(\"Red\").drop()\n  party.bank += 5\n}",
                // What a formula gives can follow anything that is stored.
                "if (reigning != null) reigning.bank += 5",
                "if (usual != null) usual.bank += 5",
            )
        open.associateWith(::told).filterValues { "formula_nullable_read" !in it } shouldBe emptyMap()
        val proven =
            listOf(
                "if (party != null) party.bank += 5",
                "if (party != null) {\n  party.bank += 5\n  coins += 1\n}",
                "if (party != null) party.bank += [1, 2].drop(1).size",
                "if (champion != null) champion.bank += 5",
                "if let club = reigning { club.bank += 5 }",
            )
        proven.associateWith(::told).filterValues { it.isNotEmpty() } shouldBe emptyMap()
    }

    test("a change writes the row of what is nearest by the name of its key") {
        val written = changing("[alice].forEach { protagonist -> coins += 5 }").formula.tree
        val assigned = written.everyPart().filterIsInstance<Assign>().single()
        (assigned.target as ResourceRead).keys.keys shouldBe setOf("protagonist")
    }

    test("a change never replaces a whole thing and never writes a key") {
        fun refusal(source: String) = changing(source).problems.single().let { it.code to it.message }
        refusal("alice.stats = stats") shouldBe
            ("formula_thing_replaced" to "A thing is changed one field at a time, as in `alice.stats.kills = ...`")
        refusal("stats.protagonist = alice") shouldBe
            ("formula_key_written" to "`protagonist` is a key: it says which one this is, so it never changes")
        refusal("stats.kills = \"many\"").first shouldBe "formula_type_mismatch"
        refusal("alice.clan?.points += 1").first shouldBe "formula_nullable_read"
    }
    test("a call with an `Id` among the keys makes a new one, given every other key and any field") {
        val calls =
            listOf(
                "Party(title = \"Red\", clan = Clan(\"Red\"))",
                "Party(\"Red\", Clan(\"Red\"), motto = \"Go\")",
                "\"Red\".Party(Clan(\"Red\"), bank = 5)",
            )
        for (call in calls) {
            val made = changing("let club = $call\nclub.bank += 5\nalice.party = club")
            made.problems shouldBe emptyList()
            made.writes shouldBe setOf(ResourceId("Party"), ResourceId("party"))
        }
    }

    test("a making call says what is missing, and nothing else makes or names one that has an `Id`") {
        fun refusal(source: String) = changing(source).problems.map { it.code to it.message }
        refusal("Party(title = \"Red\")") shouldBe listOf("formula_missing_argument" to "`clan` is missing")
        refusal("Party(id = 3, title = \"Red\", clan = Clan(\"Red\"))") shouldBe
            listOf("formula_id_given" to "Typewriter fills in `id`, so nobody gives it")
        refusal("Party.bank = 5") shouldBe
            listOf("formula_made_unnamed" to "This does not say which `Party`. Calling it makes a new one, as in `Party(...)`")
        reading("Party(title = \"Red\", clan = Clan(\"Red\"))", party) shouldAnswer
            problem("formula_make_outside_changes", at = 0..40)
    }

    test("a thing is dropped with a dot or a call, also when it may not be there") {
        for (source in listOf(
            "Clan(\"Red\").drop()",
            "drop(alice.stats)",
            "alice.party?.drop()",
            "let club = alice.party\nif (club != null) club.drop()",
        )) {
            changing(source).problems shouldBe emptyList()
        }
        // The function of a list keeps its name.
        reading("[1, 2, 3].drop(1).size") shouldAnswer type(int)
    }

    test("only a thing is dropped, and only by a change") {
        fun refusal(source: String) = changing(source).problems.single().let { it.code to it.message }
        refusal("alice.party.drop()").first shouldBe "formula_nullable_read"
        refusal("coins.drop()") shouldBe
            (
                "formula_not_droppable" to
                    "Only what a variable with fields holds can be dropped. For one value, write the value, as in `coins = ...`"
            )
        refusal("alice.drop()") shouldBe ("formula_not_droppable" to "Only what a variable with fields holds can be dropped")
        reading("stats.drop()") shouldAnswer problem("formula_drop_outside_changes")
    }

    test("nothing uses a made thing after it was dropped for certain") {
        val club = "let club = Party(\"Red\", Clan(\"Red\"))\n"

        fun refusal(source: String) = changing(club + source).problems.map { it.code to it.message }
        val gone = listOf("formula_dropped" to "`club` was dropped before this, so it is gone here")
        refusal("club.drop()\nclub.bank = 5") shouldBe gone
        refusal("club.drop()\nalice.party = club") shouldBe gone
        refusal("if (alice.coins > 5) club.drop() else drop(club)\nclub.bank = 5") shouldBe gone
        refusal("if (alice.coins > 5) {\n  club.drop()\n  club.bank = 5\n}") shouldBe gone
        // It may still be there, which only running tells.
        refusal("if (alice.coins > 5) club.drop()\nclub.bank = 5") shouldBe emptyList()
        refusal("let mine = alice.clan else club.drop()\nclub.bank = 5") shouldBe emptyList()
        // Without an `Id` it starts again with its defaults.
        changing("let mine = alice.stats\nmine.drop()\nmine.kills = 1").problems shouldBe emptyList()
    }

    test("a name used again is another thing than the one that was dropped") {
        val club = "let club = Party(\"Red\", Clan(\"Red\"))\n"
        val another = "let club = Party(\"Blue\", Clan(\"Blue\"))\n  club.drop()"

        fun refused(source: String) = changing(club + source).problems.map { it.code }
        refused("club.drop()\n[Party(\"Blue\", Clan(\"Blue\"))].forEach { club -> club.bank += 1 }") shouldBe emptyList()
        refused("club.drop()\nif let club = alice.party { club.bank += 1 }") shouldBe emptyList()
        refused("if (alice.coins > 5) {\n  $another\n} else {\n  $another\n}\nclub.bank = 5") shouldBe emptyList()
        // Only the inner one is another, so what happened to the outer one before still counts after it.
        refused("if (alice.coins >= 0) {\n  club.drop()\n  $another\n} else club.drop()\nclub.bank = 5") shouldBe listOf("formula_dropped")
    }
}
