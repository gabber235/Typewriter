package com.typewritermc.realm.formula

import com.typewritermc.engine.events.linkTo
import com.typewritermc.realm.testing.withSetup
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.maps.shouldBeEmpty
import io.kotest.matchers.shouldBe

/** What a creator reads about a thing that the changes of an entry before it dropped. */
val DroppedThingsTest by testSuite {
    test("what an entry drops is gone on its links and behind them, empty when it perhaps drops it, and there on its refused links") {
        val uses = "club.bank >= 0"
        val content =
            chain("dropped-things", parties = listOf("Party")) {
                val told = step("told", condition = reading(uses))
                val sorry = step("sorry", condition = reading(uses))
                val links = listOf(linkTo(told, reading(uses)))
                val disband = step("disband", next = links, changes = "club.drop()", otherwise = listOf(linkTo(sorry)))
                val make = step("make", next = listOf(linkTo(disband)), changes = "let club = Party()")
                val start = happening("start", next = listOf(linkTo(make)))
                mapOf("start" to start, "make" to make, "disband" to disband, "told" to told, "sorry" to sorry)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            val gone = listOf("formula_dropped" to "`club` was dropped in `disband`")
            problems(entries) shouldBe mapOf("disband" to gone, "told" to gone)

            change(entries.getValue("disband"), "if (club.bank > 5) club.drop()")
            val perhaps = listOf("formula_nullable_read" to "This may be null; use `?.`, `?:` or `if let`")
            problems(entries) shouldBe mapOf("disband" to perhaps, "told" to perhaps)

            change(entries.getValue("disband"), "club.bank = 5")
            problems(entries).shouldBeEmpty()
        }
    }
}
