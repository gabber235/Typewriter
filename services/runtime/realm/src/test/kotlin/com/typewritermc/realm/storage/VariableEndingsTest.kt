package com.typewritermc.realm.storage

import com.typewritermc.authoring.of
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.functionUse
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

private val CAROL = Protagonist(PrincipalId("minecraft", "carol"))
private val nothing: Var<Nothing?, DefinitionScope> = Var.Value(null)

/** Parties that a change makes and drops, the pet of a player, and teams that are there by their name. */
private val parties = { id: (String) -> ResourceId ->
    val party = thingType(id("Party"))
    val pet = thingType(id("Pet"))
    val team = thingType(id("Team"))
    mapOf(
        "Party" to
            KeptVariable(
                keyed("id" to IdDefinition.id.use()),
                fields(SetupField("title", textUse, Var.Value("")), SetupField("kills", intUse, Var.Value(3))),
            ),
        "Pet" to KeptVariable(keyed("id" to IdDefinition.id.use(), "owner" to player), fields(SetupField("food", intUse, Var.Value(1)))),
        "Team" to
            KeptVariable(
                keyed("name" to textUse),
                fields(SetupField("points", intUse, Var.Value(0)), SetupField("captain", player.nullable(), nothing)),
            ),
        "party" to KeptVariable(keyed("protagonist" to player), oneValue(party.nullable(), nothing)),
        "latest" to KeptVariable(emptyList(), oneValue(party.nullable(), nothing)),
        "open" to KeptVariable(emptyList(), oneValue(listType(party), Var.Value(emptyList<Any>()))),
        "rank" to KeptVariable(keyed("party" to party, "member" to player)),
        "base" to KeptVariable(keyed("team" to team)),
        "camp" to KeptVariable(keyed("party" to party), fields(SetupField("level", intUse, Var.Value(1)))),
        "shown" to KeptVariable(emptyList(), oneValue(pet.nullable(), nothing)),
        "home" to
            KeptVariable(
                keyed("protagonist" to player),
                oneValue(party.nullable(), nothing),
                listOf(Requirement(Var.Computed(Formula("value != null")), Var.Value("You need a home"))),
            ),
        "seen" to KeptVariable(),
        "left" to KeptVariable(),
    )
}

private const val MAKE = "let made = Party(title = \"Red\")\nlatest = made\nopen = [made]\nrank(made, protagonist) = 7"
private const val JOIN = "party = latest"
private const val DROP = "latest?.drop()"
private const val LOOK = "seen = open.size * 100 + (if (latest != null) 10 else 0) + (if (party != null) 1 else 0)"

/** What a change makes, and what goes when a change drops it. */
val VariableEndingsTest by testSuite {
    test("each call makes another thing, which is there from then on with what it was given") {
        val acts =
            mapOf(
                "bare" to "latest = Party()",
                "named" to "let made = Party(title = \"Red\", kills = 5)\nmade.kills += 1\nlatest = made",
                "look" to "let one = latest\nseen = if (one != null) one.kills * 10 + one.title.length else 0",
            )
        keeping("made", parties, acts) { kept ->
            kept.act("bare") shouldBe Committed
            kept.rows("Party") shouldBe 1
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 30
            kept.act("named") shouldBe Committed
            kept.rows("Party") shouldBe 2
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 63
        }
    }

    test("what is dropped takes everything it is a key of, and whatever points to it becomes empty") {
        val acts = mapOf("make" to MAKE, "join" to JOIN, "drop" to DROP, "look" to LOOK)
        keeping("dropped", parties, acts) { kept ->
            kept.act("make") shouldBe Committed
            kept.act("join") shouldBe Committed
            kept.act("join", BOB) shouldBe Committed
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 111
            kept.rows("rank") shouldBe 1

            kept.act("drop", BOB) shouldBe Committed
            for (name in listOf("Party", "rank", "party", "latest")) kept.rows(name) shouldBe 0
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 0
        }
    }

    test("a rule that needs what is dropped refuses the whole drop with its message") {
        val acts = mapOf("make" to MAKE, "settle" to "home = latest", "drop" to "seen = 5\n$DROP")
        keeping("drop-refused", parties, acts) { kept ->
            kept.act("make") shouldBe Committed
            kept.act("settle") shouldBe Committed
            kept.act("settle", BOB) shouldBe Committed
            (kept.act("drop") as Refused).message shouldBe "You need a home"
            for ((name, rows) in mapOf("Party" to 1L, "rank" to 1L, "latest" to 1L, "home" to 2L, "seen" to 0L)) {
                kept.rows(name) shouldBe
                    rows
            }
        }
    }

    test("rows that nothing can read any more do not keep what they point to") {
        val acts = mapOf("make" to MAKE, "join" to JOIN, "drop" to DROP)
        keeping("drop-unreadable", parties, acts) { kept ->
            for (act in listOf("make", "join")) kept.act(act) shouldBe Committed
            commit(
                EditIntent.createDeleteResource(id = kept.named("party")),
                *kept.holding("open", oneValue(intUse, Var.Value(0))),
                kept.changing("make", "latest = Party()"),
                kept.changing("join", "latest = null"),
            ).shouldBeCommitted()
            settle()
            kept.publish()

            kept.act("drop") shouldBe Committed

            kept.rows("Party") shouldBe 0
            kept.drain()
            kept.refusals.shouldBeEmpty()
        }
    }

    test("a row from before its variable got another key refuses no drop, and is empty when that key goes again") {
        val acts = mapOf("make" to MAKE, "settle" to "home = latest", "drop" to DROP, "look" to "seen = if (home == null) 1 else 2")
        keeping("drop-new-key", parties, acts) { kept ->
            for (act in listOf("make", "settle")) kept.act(act) shouldBe Committed
            commit(kept.addingKey("home", like = "rank")).shouldBeCommitted()
            settle()
            kept.publish()

            kept.act("drop") shouldBe Committed

            kept.rows("Party") shouldBe 0
            commit(EditIntent.createRemove(at = ValueLocation.of(kept.named("home"), KEYS), item = ADDED)).shouldBeCommitted()
            settle()
            kept.publish()
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 1
            kept.drain()
            kept.rows("home") shouldBe 0
        }
    }

    test("a Definition can lose what it gives with every change, so a check of it tells nothing about a later line") {
        val acts =
            mapOf(
                "stored" to "if (latest != null) latest.kills += 1",
                "computed" to "if (reigning != null) reigning.kills += 1",
            )
        val functions = { id: (String) -> ResourceId ->
            mapOf("reigning" to KeptFunction(thingType(id("Party")).nullable(), "latest"))
        }
        keeping("drop-computed", parties, acts, beside = KeptBeside(functions = functions)) { kept ->
            acts.keys.associateWith { act -> "formula_nullable_read" in errorsOn(kept.named(act)).map { it.code } } shouldBe
                mapOf("stored" to false, "computed" to true)
        }
    }

    test("a made thing is gone for good, so using it by another name after its drop refuses everything") {
        val acts =
            mapOf(
                "make" to MAKE,
                "use" to "let one = latest\nlet same = open\n$DROP\nif (one != null) one.kills += 1",
                "keep" to "let one = latest\n$DROP\nparty = one",
            )
        keeping("drop-used", parties, acts) { kept ->
            kept.act("make") shouldBe Committed
            for (act in listOf("use", "keep")) (kept.act(act) as Refused).message.orEmpty() shouldContain "This Party was dropped"
            kept.rows("Party") shouldBe 1
            kept.rows("party") shouldBe 0
        }
    }

    test("reading through a key that was dropped refuses everything, wherever the read is written") {
        val acts =
            mapOf(
                "make" to MAKE,
                "value" to "let one = latest\n$DROP\nif (one != null) seen = one.rank(protagonist)",
                "field" to "let one = latest\n$DROP\nif (one != null) seen = one.camp.level",
                "function" to "let one = latest\n$DROP\nif (one != null) seen = worth(one)",
            )
        val functions = { id: (String) -> ResourceId ->
            val type = functionUse(parameters = listOf("club" to thingType(id("Party"))), result = intUse)
            mapOf("worth" to KeptFunction(type, "club.camp.level"))
        }
        keeping("drop-read", parties, acts, beside = KeptBeside(functions = functions)) { kept ->
            kept.act("make") shouldBe Committed
            for (act in listOf("value", "field", "function")) {
                (kept.act(act) as Refused).message.orEmpty() shouldContain "This Party was dropped"
            }
            kept.rows("Party") shouldBe 1
            kept.held("seen") shouldBe null
        }
    }

    test("a thing without an Id starts again with its defaults, already on the next line") {
        val acts =
            mapOf(
                "score" to "let red = Team(\"Red\")\nred.points = 5\nred.base = 4",
                "restart" to "let red = Team(\"Red\")\nred.drop()\nseen = red.points * 10 + red.base\nred.points += 2",
                "look" to "seen = Team(\"Red\").points * 10 + Team(\"Red\").base",
            )
        keeping("drop-restarts", parties, acts) { kept ->
            kept.act("score") shouldBe Committed
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 54
            kept.act("restart") shouldBe Committed
            kept.held("seen") shouldBe 0
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 20
        }
    }

    test("a drop goes on without the row of a player who is gone by the time it gets to that row") {
        val acts = mapOf("make" to MAKE, "join" to JOIN, "drop" to DROP)
        keeping("drop-player-gone", parties, acts) { kept ->
            kept.act("make") shouldBe Committed
            // The drop finds the row while nobody is there for it any more, as when they are deleted between the two.
            val joins: suspend (StoredView) -> Unit = { view ->
                view.get(kept.address("party", BOB)) shouldBe null
                kept.act("join", BOB) shouldBe Committed
            }
            kept.act("drop", meanwhile = joins, beforeCommit = { kept.delete(BOB) }) shouldBe Committed
            kept.rows("Party") shouldBe 0
        }
    }

    test("more pointers than one change can empty read as empty at once, and each is still a change of its own") {
        val acts = mapOf("make" to MAKE, "join" to JOIN, "drop" to DROP, "look" to LOOK)
        val follows = { _: (String) -> ResourceId ->
            mapOf("leave" to Followed("party", "left += 1", "previous == null and value == null"))
        }
        keeping("drop-many", parties, acts, beside = KeptBeside(follows = follows), emptiedAtOnce = 1) { kept ->
            kept.act("make") shouldBe Committed
            val members = listOf(ALICE, BOB, CAROL)
            for (member in members) kept.act("join", member) shouldBe Committed
            kept.drain()
            kept.rows("party") shouldBe 3

            kept.act("drop") shouldBe Committed
            for (member in members) {
                kept.held("party", member) shouldBe null
                kept.act("look", member) shouldBe Committed
                kept.held("seen") shouldBe 0
            }
            kept.drain()
            kept.rows("party") shouldBe 0
            kept.held("left") shouldBe 3
        }
    }

    test("the end of a player ends what is theirs and empties what points to them, also when they only begin again") {
        val acts =
            mapOf(
                "adopt" to "shown = Pet(protagonist)\nTeam(\"Red\").captain = protagonist",
                "look" to "seen = (if (shown != null) 10 else 0) + (if (Team(\"Red\").captain != null) 1 else 0)",
            )
        keeping("player-ends", parties, acts) { kept ->
            suspend fun seen(): Any? {
                kept.act("look", BOB) shouldBe Committed
                return kept.held("seen")
            }
            kept.act("adopt") shouldBe Committed
            seen() shouldBe 11
            kept.reset(ALICE)
            kept.rows("Pet") shouldBe 0
            seen() shouldBe 0
            kept.act("adopt") shouldBe Committed
            kept.delete(ALICE)
            seen() shouldBe 0
        }
    }
}
