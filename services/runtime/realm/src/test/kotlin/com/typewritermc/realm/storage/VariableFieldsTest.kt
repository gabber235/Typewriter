package com.typewritermc.realm.storage

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.nullable
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What each player did, and the clan they are in. A clan can have another as its ally. */
private val clans = { id: (String) -> ResourceId ->
    val clan = thingType(id("Clan"))
    mapOf(
        "Clan" to
            KeptVariable(
                keyed("name" to textUse),
                fields(
                    SetupField("points", intUse, Var.Value(0)),
                    SetupField("ally", clan.nullable(), Var.Value(null)),
                ),
            ),
        "stats" to
            KeptVariable(
                keyed("protagonist" to player),
                fields(
                    SetupField("kills", intUse, Var.Value(0)),
                    SetupField("lives", intUse, Var.Value(3)),
                    SetupField("title", textUse.nullable(), Var.Value("Rookie")),
                ),
                listOf(
                    Requirement(
                        Var.Computed(Formula("value.kills >= previous.kills")),
                        Var.Value("Kills never go down"),
                    ),
                ),
            ),
        "membership" to KeptVariable(keyed("protagonist" to player), oneValue(clan.nullable(), Var.Value(null))),
        "seen" to KeptVariable(),
    )
}

/** What is stored for a variable with fields, each read and changed by itself. */
val VariableFieldsTest by testSuite {
    test("each field keeps its own value, and one that was never written reads its default") {
        val acts =
            mapOf(
                "fight" to "stats.kills += 4\nprotagonist.stats.lives -= 1\nstats(protagonist).kills += 1",
                "look" to "seen = stats.kills * 100 + stats.lives * 10 + (if (stats.title == \"Rookie\") 1 else 0)",
                "strip" to "stats.title = null",
            )
        keeping("fields-own", clans, acts) { kept ->
            suspend fun seen(): Any? {
                kept.act("look") shouldBe Committed
                return kept.held("seen")
            }
            seen() shouldBe 31
            kept.act("fight") shouldBe Committed
            seen() shouldBe 521
            // Nothing is a value too, and not the same as never written.
            kept.act("strip") shouldBe Committed
            seen() shouldBe 520
            kept.act("fight", BOB) shouldBe Committed
            seen() shouldBe 520
        }
    }

    test("a renamed field keeps what is stored, and a new default is read only where nothing was written") {
        val acts =
            mapOf(
                "fight" to "stats.kills += 4",
                "lookAgain" to "seen = stats.slain * 100 + stats.lives",
            )
        keeping("fields-renamed", clans, acts) { kept ->
            val list = ValuePath.root.field("holds").field("fields")

            fun set(
                field: String,
                part: ValuePath.() -> ValuePath,
                value: DataValue,
            ) = EditIntent.createSetValue(
                at = ValueLocation.of(kept.named("stats"), list.item(ItemId(value = "field-$field")).part()),
                value = value,
            )
            kept.act("fight") shouldBe Committed
            commit(
                set("kills", { field("name") }, DataValue.StringValueWrapper("slain")),
                set("lives", { field("default").field("value") }, DataValue.IntegerWrapper("7")),
                set("kills", { field("default").field("value") }, DataValue.IntegerWrapper("9")),
            ).shouldBeCommitted()
            settle()
            kept.publish()
            kept.act("lookAgain") shouldBe Committed
            kept.held("seen") shouldBe 407
        }
    }

    test("a player points to a thing, and a thing to another of its kind") {
        val acts =
            mapOf(
                "join" to "membership = Clan(\"Red\")\nClan(\"Red\").ally = Clan(\"Blue\")",
                "win" to
                    "let mine = membership\nif (mine != null) {\n  mine.points += 5\n" +
                    "  let friend = mine.ally\n  if (friend != null) friend.points += 1\n}",
                "look" to "seen = Clan(\"Red\").points * 10 + Clan(\"Blue\").points + (if (membership?.name == \"Red\") 100 else 0)",
                "leave" to "membership = null",
            )
        keeping("fields-things", clans, acts) { kept ->
            for (act in listOf("win", "join", "win", "win", "look")) kept.act(act) shouldBe Committed
            kept.held("seen") shouldBe 202
            for (act in listOf("leave", "win", "look")) kept.act(act) shouldBe Committed
            kept.held("seen") shouldBe 102
        }
    }

    test("a rule judges the whole thing by the names of its fields, and refuses the write that breaks it") {
        val acts =
            mapOf(
                "fight" to "stats.kills += 4",
                "cheat" to "stats.lives = 9\nstats.kills -= 1",
                "look" to "seen = stats.kills * 10 + stats.lives",
            )
        keeping("fields-rule", clans, acts) { kept ->
            kept.act("fight") shouldBe Committed
            (kept.act("cheat") as Refused).message shouldBe "Kills never go down"
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 43
        }
    }

    test("a row from before the variable changed its shape is refused, and stays as it is") {
        val shapes = { _: (String) -> ResourceId ->
            mapOf(
                "coins" to KeptVariable(keyed("protagonist" to player)),
                "stats" to KeptVariable(keyed("protagonist" to player), fields(SetupField("kills", intUse, Var.Value(0)))),
                "seen" to KeptVariable(),
            )
        }
        val acts =
            mapOf(
                "one" to "coins = 4",
                "field" to "stats.kills = 4",
                "count" to "seen = stats.kills",
            )
        keeping("fields-reshaped", shapes, acts) { kept ->
            for (act in listOf("one", "field")) kept.act(act) shouldBe Committed
            val before = listOf("coins", "stats").associateWith { kept.row(it, ALICE) }
            commit(
                *kept.holding("coins", fields(SetupField("gold", intUse, Var.Value(0)))),
                *kept.holding("stats", fields(SetupField("kills", textUse, Var.Value("")))),
                kept.changing("one", "coins.gold = 1"),
                kept.changing("field", "stats.kills = \"none\""),
                kept.changing("count", "if (stats.kills == \"none\") seen = 1"),
            ).shouldBeCommitted()
            settle()
            kept.publish()
            for (act in acts.keys) (kept.act(act) as Refused).message.orEmpty() shouldContain "Invalid stored variable value"
            listOf("coins", "stats").associateWith { kept.row(it, ALICE) } shouldBe before
            kept.held("seen") shouldBe null
        }
    }
}
