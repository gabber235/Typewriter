package com.typewritermc.realm.formula

import com.typewritermc.engine.events.linkTo
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.maps.shouldBeEmpty
import io.kotest.matchers.shouldBe

private const val OFFLINE = "This list can have players who are offline, whom this passes over. A change reaches them too, such as "

/** What a creator reads about an entry that goes on for each player of a list. */
val ForEachMemberTest by testSuite {
    test("behind it everything is about the player of its way, while its own changes are about whom the chain ran for") {
        val content =
            chain("each-player", variables = listOf("coins")) {
                val paid = step("paid", changes = "coins += 1\neach.protagonist.coins += 1\nstart.event.protagonist.coins += 1")
                val greet = step("greet", inputs = mapOf("protagonist" to player), changes = "coins += 1")
                val links = listOf(linkTo(paid, reading("protagonist.coins > 3")), linkTo(greet))
                val each = forEach("each", "[event.protagonist]", next = links, changes = "coins += 1")
                mapOf("start" to happening("start", next = listOf(linkTo(each))), "each" to each, "paid" to paid, "greet" to greet)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            problems(entries).shouldBeEmpty()
        }
    }

    test("a list of players that comes from what is stored warns that it passes over who is offline, however it got there") {
        val stored = "coins.all.map { it.protagonist }"
        val players = listType(player)
        val content =
            chain("each-offline", variables = listOf("coins"), lists = mapOf("everybody" to stored)) {
                val near = forEach("near", "[event.protagonist].filter { it.coins > 5 }")
                val here = forEach("here", stored)
                val named = forEach("named", "everybody")
                val filled = forEach("filled", "members", inputs = mapOf("members" to players))
                val kept = forEach("kept", "members.filter { it != protagonist }")
                val pay = step("pay", next = listOf(linkTo(kept), linkTo(filled)), changes = "let members = $stored\nlet amount = coins")
                val next = listOf(near, here, named).map { linkTo(it) } + linkTo(pay)
                val lists = mapOf("near" to near, "here" to here, "named" to named, "filled" to filled, "kept" to kept)
                lists + mapOf("start" to happening("start", next = next), "pay" to pay)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            problems(entries).shouldBeEmpty()

            fun warned(list: String) = listOf("$OFFLINE`$list.forEach { it.coins += 25 }`.")

            suspend fun offline(entry: String) = warningsOn(entries.getValue(entry)).filter { it.startsWith(OFFLINE) }
            offline("near") shouldBe emptyList()
            offline("here") shouldBe warned("players")
            offline("named") shouldBe warned("everybody")
            offline("filled") shouldBe warned("members")
            offline("kept") shouldBe warned("players")
        }
    }
}
