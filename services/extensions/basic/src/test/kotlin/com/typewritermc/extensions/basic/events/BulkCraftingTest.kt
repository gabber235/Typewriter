package com.typewritermc.extensions.basic.events

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

/** One click can empty a crafting grid, as far as the ingredients and the inventory allow. */
val BulkCraftingTest by testSuite {
    listOf(
        Triple("the scarcest ingredient decides how often it crafts", BulkCraft(4, listOf(3, 10), room = 640), 12),
        Triple("it stops once the inventory is full", BulkCraft(1, listOf(64), room = 5), 5),
        Triple("a craft that fits in part still happens, and the game drops the rest", BulkCraft(4, listOf(64), room = 6), 8),
        Triple("nothing is crafted without room", BulkCraft(4, listOf(64), room = 0), 0),
        Triple("thrown items need no room", BulkCraft(4, listOf(5), room = null), 20),
        Triple("an empty grid crafts nothing", BulkCraft(4, emptyList(), room = 640), 0),
    ).forEach { (name, craft, expected) ->
        test(name) { withClue(craft) { craft.total shouldBe expected } }
    }
}
