package com.typewritermc.realm.storage

import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.textUse
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.functionUse
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.kernel.v1.resource_id.ResourceId

private val CAROL = Protagonist(PrincipalId("minecraft", "carol"))
private val nothing: Var<Nothing?, DefinitionScope> = Var.Value(null)

/** Clubs that their members point to, so a club never lists them, and the coins of each player. */
private val clubs = { id: (String) -> ResourceId ->
    val club = thingType(id("Club"))
    mapOf(
        "Club" to
            KeptVariable(
                keyed("id" to IdDefinition.id.use()),
                fields(
                    SetupField("title", textUse, Var.Value("")),
                    SetupField("bank", intUse, Var.Value(0)),
                    SetupField("overlord", club.nullable(), nothing),
                ),
                rules = mapOf("not value.follow { it.overlord }.contains(value)" to "It would rule itself"),
            ),
        "joined" to
            KeptVariable(
                keyed("protagonist" to player),
                oneValue(club.nullable(), nothing),
                rules = mapOf("(value?.members?.size ?: 0) <= 2" to "This club is full"),
            ),
        "coins" to
            KeptVariable(
                keyed("protagonist" to player),
                rules = mapOf("value >= previous or protagonist.joined == null" to "Members never pay"),
            ),
        "first" to KeptVariable(emptyList(), oneValue(club.nullable(), nothing)),
        "second" to KeptVariable(emptyList(), oneValue(club.nullable(), nothing)),
        "board" to KeptVariable(emptyList(), oneValue(listType(intUse), Var.Value(emptyList<Any>()))),
    )
}

private val members = { id: (String) -> ResourceId ->
    val type = functionUse(parameters = listOf("club" to thingType(id("Club"))), result = listType(player))
    mapOf("members" to KeptFunction(type, "joined.all.filter { it.value == club }.map { it.protagonist }"))
}

private val acts =
    mapOf(
        "found" to
            "let red = Club(title = \"Red\", bank = 150)\nlet blue = Club(title = \"Blue\", bank = 50, overlord = red)\n" +
            "first = red\nsecond = blue",
        "join" to "joined = first",
        "switch" to "joined = second",
        "leave" to "joined = null",
        "count" to "board = [first?.members?.size ?: 0, second?.members?.size ?: 0, joined.all.size, Club.all.size]",
        "drop" to "first?.drop()\nboard = [joined.all.size, Club.all.size]",
    )

/** What a formula asks of every stored row of a variable, and a rule that asks it. */
val VariableRowsTest by testSuite {
    test("who is in a club is asked from what each player points to, which a change of a player and a drop keep right") {
        keeping("rows-members", clubs, acts, beside = KeptBeside(functions = members)) { kept ->
            suspend fun counted(): Any? {
                kept.act("count") shouldBe Committed
                return kept.held("board")
            }
            kept.act("found") shouldBe Committed
            counted() shouldBe listOf(0, 0, 0, 2)
            for (who in listOf(ALICE, BOB)) kept.act("join", who) shouldBe Committed
            counted() shouldBe listOf(2, 0, 2, 2)
            kept.act("switch", BOB) shouldBe Committed
            counted() shouldBe listOf(1, 1, 2, 2)
            kept.act("leave", BOB) shouldBe Committed
            counted() shouldBe listOf(1, 0, 1, 2)
            // The rows are as this change leaves them so far, before anything is stored.
            kept.act("drop") shouldBe Committed
            kept.held("board") shouldBe listOf(0, 1)
        }
    }

    test("every row is a list like any other, also with fields, where each row is the thing") {
        val asked =
            acts +
                mapOf(
                    "five" to "coins = 5",
                    "nine" to "coins = 9",
                    "seven" to "coins = 7",
                    "best" to "board = coins.all.sortedByDescending { it.value }.take(2).map { it.value }",
                    "rich" to "board = Club.all.filter { it.bank > 100 }.map { it.bank }",
                    "mine" to "board = coins.all.filter { it.protagonist == protagonist }.map { it.value }",
                )
        keeping("rows-lists", clubs, asked, beside = KeptBeside(functions = members)) { kept ->
            kept.act("five") shouldBe Committed
            kept.act("nine", BOB) shouldBe Committed
            kept.act("seven", CAROL) shouldBe Committed
            for ((act, found) in mapOf("best" to listOf(9, 7), "mine" to listOf(5))) {
                kept.act(act) shouldBe Committed
                kept.held("board") shouldBe found
            }
            kept.act("found") shouldBe Committed
            kept.act("rich") shouldBe Committed
            kept.held("board") shouldBe listOf(150)
        }
    }

    test("what a filter compares with is only needed once the filter gets to it") {
        val average = { _: (String) -> ResourceId -> mapOf("average" to KeptFunction(intUse, "total / players")) }
        val asked =
            mapOf(
                "guarded" to "board = coins.all.filter { players > 0 and it.value == average }.map { it.value }",
                "plain" to "board = coins.all.filter { it.value == average }.map { it.value }",
                "earn" to "coins = 6",
                "share" to "total = 12\nplayers = 2",
            )
        val variables = { id: (String) -> ResourceId -> clubs(id) + mapOf("players" to KeptVariable(), "total" to KeptVariable()) }
        keeping("rows-unneeded", variables, asked, beside = KeptBeside(functions = { members(it) + average(it) })) { kept ->
            suspend fun found(act: String): Any? {
                kept.act(act) shouldBe Committed
                return kept.held("board")
            }
            found("plain") shouldBe emptyList<Int>()
            kept.act("earn") shouldBe Committed
            found("guarded") shouldBe emptyList<Int>()
            (kept.act("plain") as Refused).message shouldContain "Dependency"
            kept.act("share") shouldBe Committed
            for (act in listOf("guarded", "plain")) found(act) shouldBe listOf(6)
        }
    }

    test("a rule counts the members as the whole change leaves them, so of two players who take the last place one gets it") {
        keeping("rows-full", clubs, acts, beside = KeptBeside(functions = members)) { kept ->
            kept.act("found") shouldBe Committed
            kept.act("join") shouldBe Committed
            val late = kept.act("join", BOB) { kept.act("join", CAROL) shouldBe Committed }
            late shouldBe Refused("This club is full")
            kept.held("joined", BOB) shouldBe null
            kept.act("leave") shouldBe Committed
            kept.act("join", BOB) shouldBe Committed
        }
    }

    test("a rule reads the thing itself, its keys and other variables") {
        val ruled =
            acts +
                mapOf(
                    "circle" to "let red = first\nif (red != null) red.overlord = second",
                    "earn" to "coins += 5",
                    "pay" to "coins -= 1",
                )
        keeping("rows-rules", clubs, ruled, beside = KeptBeside(functions = members)) { kept ->
            kept.act("found") shouldBe Committed
            kept.act("circle") shouldBe Refused("It would rule itself")
            for (act in listOf("earn", "pay", "join", "earn")) kept.act(act) shouldBe Committed
            kept.act("pay") shouldBe Refused("Members never pay")
            kept.act("earn", BOB) shouldBe Committed
            kept.act("pay", BOB) shouldBe Committed
            kept.held("coins", ALICE) shouldBe 9
        }
    }
}
