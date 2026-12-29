package com.typewritermc.realm.storage

import com.typewritermc.authoring.of
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.IdDefinition
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.integer
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Instant
import com.typewritermc.stored.Kept as Given

private val moment = ScalarKind.TIMESTAMP.use
private val nothing: Var<Nothing?, DefinitionScope> = Var.Value(null)

/** A party with its kills and its bank, the debt of one player to another, and what the events on those leave behind. */
private val town = { id: (String) -> ResourceId ->
    mapOf(
        "Party" to
            KeptVariable(
                keyed("id" to IdDefinition.id.use()),
                fields(
                    SetupField("kills", intUse, Var.Value(0)),
                    SetupField("bank", intUse, Var.Value(0)),
                    SetupField("ends", moment.nullable(), nothing),
                    SetupField("rival", thingType(id("Party")).nullable(), nothing),
                ),
            ),
        "latest" to KeptVariable(emptyList(), oneValue(thingType(id("Party")).nullable(), nothing)),
        "debt" to KeptVariable(keyed("from" to player, "to" to player)),
        "tokens" to KeptVariable(keyed("protagonist" to player)),
        "worth" to KeptVariable(keyed("from" to player)),
        "visits" to KeptVariable(keyed("place" to textUse)),
        "member" to KeptVariable(keyed("protagonist" to player), oneValue(thingType(id("Party")).nullable(), nothing)),
        "leader" to KeptVariable(emptyList(), oneValue(player.nullable(), nothing)),
        "former" to KeptVariable(emptyList(), oneValue(player.nullable(), nothing)),
        "past" to KeptVariable(emptyList(), oneValue(thingType(id("Party")).nullable(), nothing)),
        "roster" to KeptVariable(emptyList(), oneValue(listType(player), Var.Value(emptyList<Any>()))),
        "meal" to KeptVariable(keyed("place" to textUse), oneValue(moment.nullable(), nothing)),
        "seen" to KeptVariable(),
        "paid" to KeptVariable(),
    )
}

private fun scored(line: String) = "let club = latest\nif (club != null) { $line }"

/** What an event on any variable is given, and which changes start it. */
val FollowedVariablesTest by testSuite {
    test("an event on a thing sees every change of it as it was then, and only the fields its condition reads start it") {
        val acts =
            mapOf(
                "make" to "latest = Party(kills = 99)",
                "score" to scored("club.kills += 1"),
                "lose" to scored("club.kills -= 50"),
                "look" to scored("seen = club.kills * 10000 + club.bank"),
            )
        val follows = { _: (String) -> ResourceId ->
            mapOf(
                "hundred" to Followed("Party", "value.bank += 500", "previous.kills < 100 and value.kills >= 100"),
                // The bank it writes would start it again without end if every field did.
                "above" to Followed("Party", "value.bank += 1\npaid += value.kills", "value.kills >= 100"),
            )
        }
        keeping("followed-fields", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            for (act in listOf("make", "score", "lose")) kept.act(act) shouldBe Committed
            kept.drain()
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 500_501
            // Its changes read the party as it is by now.
            kept.held("paid") shouldBe 50
            kept.refusals.shouldBeEmpty()
        }
    }

    test("an event reads the keys of its variable by name, and only one called protagonist says for whom its links start") {
        val acts =
            mapOf(
                "lend" to "debt(protagonist, protagonist) += 5",
                "earn" to "tokens += 3",
                "visit" to "visits(\"the mill\") += 1",
            )
        val follows = { _: (String) -> ResourceId ->
            mapOf(
                "owe" to Followed("debt", "worth(to) -= value - previous", "from == to"),
                "reward" to Followed("tokens", "worth(protagonist) += value"),
                "count" to Followed("visits", "seen += place.length", "place != \"\""),
            )
        }
        keeping("followed-keys", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            val told =
                kept.told {
                    for (act in listOf("lend", "earn", "visit")) kept.act(act) shouldBe Committed
                    kept.drain()
                }
            kept.held("worth", ALICE) shouldBe -2
            kept.held("seen") shouldBe 8
            told shouldBe listOf("reward" to setOf("protagonist", "value", "previous"))
            kept.waiting() shouldContainExactlyInAnyOrder
                listOf("owe" to setOf("from", "to", "value", "previous"), "count" to setOf("place", "value", "previous"))
        }
    }

    test("what an earlier change of a thing still had to start ends when the thing is dropped") {
        val acts = mapOf("make" to "latest = Party(kills = 5)", "score" to scored("club.kills += 1"), "drop" to "latest?.drop()")
        val follows = { _: (String) -> ResourceId -> mapOf("every" to Followed("Party", "paid += 1")) }
        keeping("followed-dropped", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            kept.act("make") shouldBe Committed
            kept.drain()
            kept.held("paid") shouldBe 1
            kept.act("score") shouldBe Committed
            kept.act("drop") shouldBe Committed
            kept.drain()
            kept.held("paid") shouldBe 1
            kept.refusals.shouldBeEmpty()
        }
    }

    test("an event can drop a thing that somebody points to who only began after the event") {
        val acts = mapOf("make" to "latest = Party()", "score" to scored("club.kills += 1"), "join" to "member = latest")
        val follows = { _: (String) -> ResourceId -> mapOf("disband" to Followed("Party", "value.drop()", "value.kills == 1")) }
        keeping("followed-newcomer", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            for (act in listOf("make", "score")) kept.act(act) shouldBe Committed
            kept.act("join", BOB) shouldBe Committed
            kept.drain()
            for (name in listOf("Party", "member")) kept.rows(name) shouldBe 0
            kept.refusals.shouldBeEmpty()
        }
    }

    test("an event that runs late reads whatever ended since its change as empty") {
        val acts =
            mapOf(
                "lead" to "leader = protagonist",
                "sign" to "if let first = leader { roster = [first, protagonist] }",
                "make" to "latest = Party()",
                "join" to "member = latest",
                "leave" to "member?.drop()",
            )
        val follows = { _: (String) -> ResourceId ->
            mapOf(
                "succeed" to Followed("leader", "former = previous"),
                "replace" to Followed("latest", "past = previous"),
                "count" to Followed("roster", "seen += value.size"),
            )
        }
        keeping("followed-ended", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            for (end in listOf(kept::delete, kept::wipe)) {
                kept.act("lead") shouldBe Committed
                kept.drain()
                kept.act("lead", BOB) shouldBe Committed
                end(ALICE)
                kept.drain()
                kept.held("former") shouldBe null
            }

            for (act in listOf("make", "join")) kept.act(act) shouldBe Committed
            kept.drain()
            for (act in listOf("make", "leave")) kept.act(act) shouldBe Committed
            kept.drain()
            kept.rows("Party") shouldBe 1
            kept.held("past") shouldBe null

            kept.act("lead") shouldBe Committed
            kept.act("sign", BOB) shouldBe Committed
            kept.delete(ALICE)
            kept.drain()
            // The change left one of the two, and that the other went is a change of its own.
            kept.held("seen") shouldBe 2
            kept.refusals.shouldBeEmpty()
        }
    }

    test("a moment of a row from before its variable got another key is refused once, with why") {
        val acts = mapOf("cook" to "meal(\"the mill\") = now + 1.minutes")
        val follows = { _: (String) -> ResourceId -> mapOf("served" to Followed("meal", "seen += 1", deadline = "value")) }
        keeping("followed-new-key", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            kept.act("cook") shouldBe Committed
            kept.drain()
            commit(kept.addingKey("meal", like = "tokens")).shouldBeCommitted()
            settle()
            kept.publish()
            kept.now = Instant.ofEpochSecond(61)
            kept.drain()
            kept.refusals.single() shouldContain "This was made before it had the key"
            kept.held("seen") shouldBe null
        }
    }

    test("a field that empties because what it pointed to was dropped starts only the events that read it") {
        val acts =
            mapOf(
                "first" to "latest = Party()",
                "second" to "latest = Party(kills = 7, rival = latest)",
                "drop" to "latest?.rival?.drop()",
            )
        val follows = { _: (String) -> ResourceId ->
            mapOf(
                "alone" to Followed("Party", "paid += 1", "value.rival == null and value.kills == 7"),
                "strong" to Followed("Party", "seen += 1", "value.kills == 7"),
            )
        }
        keeping("followed-emptied", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            for (act in listOf("first", "second")) kept.act(act) shouldBe Committed
            kept.drain()
            kept.held("paid") shouldBe null
            kept.held("seen") shouldBe 1
            kept.act("drop") shouldBe Committed
            kept.drain()
            kept.held("paid") shouldBe 1
            kept.held("seen") shouldBe 1
            kept.refusals.shouldBeEmpty()
        }
    }

    test("a deadline in a field of a thing changes that thing once its moment has passed") {
        val acts = mapOf("make" to "latest = Party(kills = 60, ends = now + 1.minutes)", "look" to scored("seen = club.bank"))
        val follows = { _: (String) -> ResourceId ->
            mapOf("over" to Followed("Party", "value.bank += value.kills\nvalue.ends = null", deadline = "value.ends"))
        }
        keeping("followed-deadline", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            kept.act("make") shouldBe Committed
            kept.drain()
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 0
            kept.now = Instant.ofEpochSecond(61)
            kept.drain()
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 60
            kept.waiting() shouldBe listOf("over" to setOf("id", "value"))
            kept.refusals.shouldBeEmpty()
        }
    }

    test("changes give back what is asked for as it was at that line, and nothing once they are refused or ended before it") {
        val acts =
            mapOf(
                "earn" to "let before = tokens\ntokens += 3\nlet gained = tokens - before\nlet unasked = 1",
                "close" to "let before = tokens\nrequire(false, \"Closed\")",
                "look" to "let club = latest else paid += 1\nlet kills = club.kills",
            )
        keeping("followed-lets", town, acts) { kept ->
            fun given(attempt: Attempt) = (attempt as Given).values.mapValues { (_, value) -> value.actualType to value.payload }

            fun number(value: Long) = intUse to DataValue.integer(value)
            given(kept.act("earn", keeps = setOf("before", "gained"))) shouldBe mapOf("before" to number(0), "gained" to number(3))
            given(kept.act("earn", keeps = setOf("before"))) shouldBe mapOf("before" to number(3))
            kept.act("earn") shouldBe Committed
            kept.act("close", keeps = setOf("before")) shouldBe Refused("Closed")
            kept.act("look", keeps = setOf("club", "kills")) shouldBe Committed
            kept.held("paid") shouldBe 1
        }
    }

    test("an event gives its links the lets that something behind it reads, for a player and on a server") {
        val acts = mapOf("lend" to "debt(protagonist, protagonist) += 5", "earn" to "tokens += 3")
        val follows = { _: (String) -> ResourceId ->
            mapOf(
                "owe" to Followed("debt", "let had = seen\nseen = value\nlet unread = 1", after = "had == 0"),
                "reward" to Followed("tokens", "let had = seen\nseen = value", after = "had > value"),
            )
        }
        keeping("followed-lets-events", town, acts, beside = KeptBeside(follows = follows)) { kept ->
            val told =
                kept.told {
                    for (act in listOf("lend", "earn")) kept.act(act) shouldBe Committed
                    kept.drain()
                }
            kept.refusals.shouldBeEmpty()
            told shouldBe listOf("reward" to setOf("protagonist", "value", "previous", "had"))
            kept.waiting() shouldBe listOf("owe" to setOf("from", "to", "value", "previous", "had"))
        }
    }
}
