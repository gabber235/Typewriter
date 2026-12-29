package com.typewritermc.realm.storage

import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.IdDefinition
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Instant

private val nobody: Var<Nothing?, DefinitionScope> = Var.Value(null)
private val perPlayer = keyed("protagonist" to player)

private fun number(name: String) = SetupField(name, intUse, Var.Value(0))

/** What a player has of their own, with and without a requirement, and what points to them or to their pet. */
private val belongings = { id: (String) -> ResourceId ->
    val pet = thingType(id("Pet"))
    val party = thingType(id("Party"))
    mapOf(
        "coins" to KeptVariable(perPlayer),
        "xp" to KeptVariable(perPlayer, rules = mapOf("value >= previous" to "XP is earned")),
        "stats" to
            KeptVariable(
                perPlayer,
                fields(number("skill"), number("deaths")),
                rules = mapOf("value.skill >= previous.skill" to "Stats stay"),
            ),
        "Party" to
            KeptVariable(
                keyed("id" to IdDefinition.id.use()),
                fields(SetupField("leader", player.nullable(), nobody), SetupField("deputy", player.nullable(), nobody)),
                rules = mapOf("value.leader != null" to "A party needs a leader"),
            ),
        "latest" to KeptVariable(emptyList(), oneValue(party.nullable(), nobody)),
        "Pet" to
            KeptVariable(
                keyed("id" to IdDefinition.id.use(), "owner" to player),
                fields(number("food")),
                rules = mapOf("value.food >= previous.food" to "A pet never hungers"),
            ),
        "mood" to KeptVariable(keyed("pet" to pet)),
        "bond" to KeptVariable(keyed("pet" to pet), rules = mapOf("value >= previous" to "A bond only grows")),
        "shown" to KeptVariable(emptyList(), oneValue(pet.nullable(), nobody)),
        "star" to KeptVariable(emptyList(), oneValue(pet.nullable(), nobody), rules = mapOf("value != null" to "The show needs a star")),
        "debt" to KeptVariable(perPlayer),
        "purse" to KeptVariable(perPlayer, rules = mapOf("value >= debt(protagonist)" to "Pay your debt first")),
        "limit" to KeptVariable(perPlayer),
        "spent" to
            KeptVariable(
                perPlayer,
                rules = mapOf("value >= previous" to "Spent is spent", "value <= limit(protagonist)" to "Over the limit"),
            ),
        "boost" to
            KeptVariable(
                perPlayer,
                fields(SetupField("ends", ScalarKind.TIMESTAMP.use.nullable(), nobody), number("used")),
                rules = mapOf("value.used >= previous.used" to "Boosts are counted"),
            ),
        "hero" to KeptVariable(emptyList(), oneValue(player.nullable(), nobody)),
        "rival" to KeptVariable(perPlayer, oneValue(player.nullable(), nobody)),
        "mate" to KeptVariable(keyed("pet" to pet), oneValue(player.nullable(), nobody)),
        "favourite" to KeptVariable(perPlayer, oneValue(pet.nullable(), nobody)),
        "floor" to KeptVariable(),
        "score" to KeptVariable(perPlayer, rules = mapOf("value >= floor" to "Too low")),
        "seen" to KeptVariable(),
    )
}

private const val ADOPT = "let pet = Pet(protagonist, food = 3)\npet.mood = 5\nshown = pet"

/** What a reset, a delete and a wipe of a player leave of what is stored for them. */
val PlayerResetTest by testSuite {
    test("what a requirement refuses to reset keeps its whole value, and everything else has its default again") {
        val acts =
            mapOf(
                "play" to "coins = 40\nxp = 7\nstats.skill = 5\nstats.deaths = 2\nlatest = Party(leader = protagonist)",
                "look" to
                    "seen = coins * 1000 + xp * 100 + stats.skill * 10 + stats.deaths + " +
                    "(if (latest?.leader == protagonist) 10000 else 0)",
            )
        keeping("reset-kept", belongings, acts) { kept ->
            kept.act("play") shouldBe Committed
            kept.act("play", BOB) shouldBe Committed
            kept.act("play") shouldBe Committed

            kept.resetKeeping(ALICE) shouldBe mapOf("xp" to "XP is earned", "stats" to "Stats stay", "Party" to "A party needs a leader")
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 10752
            kept.held("coins", BOB) shouldBe 40
        }
    }

    test("a reset that a requirement refuses changes nothing by default, and tells what would stay when it goes on") {
        val acts =
            mapOf(
                "start" to "coins = 40\nshown = Pet(protagonist, food = 3)\nboost.ends = now + 1.minutes\nboost.used = 1",
                "look" to "seen = coins * 10 + (if (shown?.food == 3) 1 else 0)",
            )
        val follows = { _: (String) -> ResourceId -> mapOf("over" to Followed("boost", "coins += 60", deadline = "value.ends")) }
        keeping("reset-blocked", belongings, acts, beside = KeptBeside(follows = follows)) { kept ->
            kept.act("start") shouldBe Committed
            kept.drain()
            val lifetime = kept.lifetime(ALICE)

            val blockers = kept.blocked(ALICE)

            blockers shouldBe mapOf("boost" to "Boosts are counted")
            kept.lifetime(ALICE) shouldBe lifetime
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 401
            kept.now = Instant.ofEpochSecond(61)
            kept.drain()
            kept.held("coins", ALICE) shouldBe 100
            kept.resetKeeping(ALICE) shouldBe blockers
            kept.held("coins", ALICE) shouldBe null
        }
    }

    test("a requirement judges what the whole reset leaves, and what a kept value needs stays with it") {
        val acts =
            mapOf(
                "owe" to "debt = 30\npurse = 50",
                "spend" to "limit = 100\nspent = 20",
                "win" to "score = 5",
                "raise" to "floor = 60",
            )
        keeping("reset-together", belongings, acts) { kept ->
            kept.act("owe") shouldBe Committed
            kept.reset(ALICE)
            for (name in listOf("debt", "purse")) kept.held(name, ALICE) shouldBe null

            kept.act("spend") shouldBe Committed
            kept.resetKeeping(ALICE) shouldBe mapOf("spent" to "Spent is spent", "limit" to "Over the limit")
            kept.held("limit", ALICE) shouldBe 100

            // A requirement that does not hold already keeps nothing.
            kept.delete(ALICE)
            for (act in listOf("win", "raise")) kept.act(act) shouldBe Committed
            kept.reset(ALICE)
            kept.held("score", ALICE) shouldBe null
        }
    }

    test("a pet goes with its player whatever its own requirements say, unless something may not lose it") {
        val acts =
            mapOf(
                "adopt" to "$ADOPT\npet.bond = 4",
                "perform" to "$ADOPT\npet.bond = 4\nstar = pet",
                "look" to "let pet = shown\nseen = if (pet != null) pet.food * 100 + pet.mood * 10 + pet.bond else 0",
            )
        keeping("reset-pet", belongings, acts) { kept ->
            kept.act("adopt") shouldBe Committed
            kept.reset(ALICE)
            for (name in listOf("Pet", "mood", "bond")) kept.rows(name) shouldBe 0
            kept.act("look", BOB) shouldBe Committed
            kept.held("seen") shouldBe 0

            kept.act("perform") shouldBe Committed
            val needed = "The show needs a star"
            kept.resetKeeping(ALICE) shouldBe mapOf("star" to needed, "Pet" to needed, "bond" to "A bond only grows")
            kept.act("look", BOB) shouldBe Committed
            kept.held("seen") shouldBe 304
        }
    }

    test("a row from before its variable got another key goes with a reset, whatever a requirement says") {
        keeping("reset-new-key", belongings, mapOf("play" to "xp = 7")) { kept ->
            kept.act("play") shouldBe Committed
            commit(kept.addingKey("xp", like = "mood")).shouldBeCommitted()
            settle()
            kept.publish()
            kept.reset(ALICE)
            kept.rows("xp") shouldBe 0
        }
    }

    test("a row that nothing can read any more stops no reset, also when it points to what stays") {
        val acts =
            mapOf(
                "perform" to "$ADOPT\nstar = pet",
                "like" to "favourite = shown",
                "look" to "seen = star?.food ?: 0",
            )
        keeping("reset-unreadable", belongings, acts) { kept ->
            kept.act("perform") shouldBe Committed
            kept.act("like", BOB) shouldBe Committed
            commit(
                EditIntent.createDeleteResource(id = kept.named("favourite")),
                kept.changing("like", "shown = null"),
            ).shouldBeCommitted()
            settle()
            kept.publish()

            val needed = "The show needs a star"
            for (reset in listOf(kept::blocked, kept::resetKeeping)) reset(ALICE) shouldBe mapOf("star" to needed, "Pet" to needed)
            kept.drain()
            kept.refusals.shouldBeEmpty()
            kept.act("look", BOB) shouldBe Committed
            kept.held("seen") shouldBe 3
        }
    }

    test("a row that already reads as empty goes with its owner too, and starts nothing after that") {
        val acts =
            mapOf(
                "stand" to "hero = protagonist",
                "face" to "rival = hero\nlet pet = Pet(protagonist)\npet.mate = hero\nshown = pet",
                "part" to "shown?.drop()",
            )
        val follows = { _: (String) -> ResourceId ->
            mapOf(
                "feud" to Followed("rival", "floor += 1"),
                "widow" to Followed("mate", "seen += 1"),
            )
        }
        keeping("reset-emptied", belongings, acts, beside = KeptBeside(follows = follows)) { kept ->
            suspend fun after(
                counted: Map<String, String>,
                end: suspend () -> Unit,
            ) {
                kept.act("stand", BOB) shouldBe Committed
                kept.act("face") shouldBe Committed
                kept.drain()
                val before = counted.values.associateWith { kept.held(it) }
                kept.wipe(BOB)
                end()
                for (name in counted.keys) kept.rows(name) shouldBe 0
                kept.drain()
                counted.values.associateWith { kept.held(it) } shouldBe before
            }
            val all = mapOf("rival" to "floor", "mate" to "seen")
            after(all) { kept.wipe(ALICE) }
            after(all) { kept.reset(ALICE) }
            after(mapOf("mate" to "seen")) { kept.act("part") shouldBe Committed }
        }
    }

    test("what a reset keeps still tells who follows it what an earlier end emptied in it") {
        val acts = mapOf("stand" to "hero = protagonist", "found" to "latest = Party(leader = protagonist, deputy = hero)")
        val follows = { _: (String) -> ResourceId -> mapOf("vacant" to Followed("Party", "seen += 1", "value.deputy == null")) }
        keeping("reset-tells", belongings, acts, beside = KeptBeside(follows = follows)) { kept ->
            kept.act("stand", BOB) shouldBe Committed
            kept.act("found") shouldBe Committed
            kept.drain()
            kept.held("seen") shouldBe null
            kept.delete(BOB)
            kept.resetKeeping(ALICE) shouldBe mapOf("Party" to "A party needs a leader")
            kept.drain()
            kept.held("seen") shouldBe 1
        }
    }

    test("what is empty is set by ?=, in a field as in one value, and what holds something stays as it is") {
        val acts =
            mapOf(
                "stand" to "hero = protagonist",
                "found" to "latest = Party(leader = protagonist, deputy = hero)",
                "clear" to "hero = null\nif let party = latest { party.deputy = null }",
                "fill" to "hero ?= protagonist\nif let party = latest { party.deputy ?= protagonist }",
                "look" to "seen = (if (hero == protagonist) 10 else 0) + (if (latest?.deputy == protagonist) 1 else 0)",
            )
        val ends =
            mapOf<String, suspend (Kept) -> Unit>(
                "cleared" to { kept -> kept.act("clear") shouldBe Committed },
                "deleted" to { kept -> kept.delete(ALICE) },
                "wiped" to { kept -> kept.wipe(ALICE) },
            )
        for ((how, end) in ends) {
            keeping("reset-refilled-$how", belongings, acts) { kept ->
                suspend fun filled(): Any? {
                    for (act in listOf("fill", "look")) kept.act(act, BOB) shouldBe Committed
                    return kept.held("seen")
                }
                kept.act("stand") shouldBe Committed
                kept.act("found", BOB) shouldBe Committed
                filled() shouldBe 0
                end(kept)
                filled() shouldBe 11
            }
        }
    }

    test("a change is refused when who made it ended meanwhile, and only tried again when somebody it found did") {
        val acts =
            mapOf(
                "play" to "coins = 40",
                "count" to "seen = coins.all.size",
                "stand" to "hero = protagonist",
                "reward" to "let best = hero\nif (best != null) best.coins += 5",
            )
        keeping("reset-meanwhile", belongings, acts) { kept ->
            for (who in listOf(ALICE, BOB)) kept.act("play", who) shouldBe Committed
            kept.act("count", beforeCommit = { kept.wipe(BOB) }) shouldBe Committed
            kept.held("seen") shouldBe 1

            kept.act("stand", BOB) shouldBe Committed
            val again: suspend () -> Unit = {
                kept.wipe(BOB)
                kept.act("stand", BOB) shouldBe Committed
            }
            kept.act("reward", beforeCommit = again) shouldBe Refused("Missing owner lifetime")
            kept.held("coins", BOB) shouldBe null

            kept.act("count", beforeCommit = { kept.wipe(ALICE) }) shouldBe Refused("Owner lifetime ended")
        }
    }

    test("a value that stays after a reset still waits for its moment") {
        val acts = mapOf("start" to "boost.ends = now + 1.minutes\nboost.used = 1")
        val follows = { _: (String) -> ResourceId -> mapOf("over" to Followed("boost", "coins += 60", deadline = "value.ends")) }
        keeping("reset-waits", belongings, acts, beside = KeptBeside(follows = follows)) { kept ->
            kept.act("start") shouldBe Committed
            kept.drain()
            kept.resetKeeping(ALICE) shouldBe mapOf("boost" to "Boosts are counted")
            kept.now = Instant.ofEpochSecond(61)
            kept.drain()
            kept.held("coins", ALICE) shouldBe 60
        }
    }

    test("a delete and a wipe ask no requirement and leave nothing, and only after a wipe the player can go on at once") {
        val acts = mapOf("play" to "xp = 7\nstar = Pet(protagonist)\nlatest = Party(leader = protagonist)", "earn" to "xp += 1")
        val gone = "seen = if (star == null and latest?.leader == null) 1 else 0"
        keeping("reset-wipe", belongings, acts + ("look" to gone)) { kept ->
            suspend fun leavesNothing() {
                for (name in listOf("xp", "Pet")) kept.rows(name) shouldBe 0
                kept.act("look", BOB) shouldBe Committed
                kept.held("seen") shouldBe 1
            }
            kept.act("play") shouldBe Committed
            kept.wipe(ALICE)
            leavesNothing()
            kept.lifetime(ALICE) shouldNotBe null
            kept.act("earn") shouldBe Committed
            kept.held("xp", ALICE) shouldBe 1

            kept.act("play") shouldBe Committed
            kept.delete(ALICE)
            kept.lifetime(ALICE) shouldBe null
            leavesNothing()
        }
    }
}
