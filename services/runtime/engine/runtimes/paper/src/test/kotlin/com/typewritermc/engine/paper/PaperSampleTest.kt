package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.item.ItemMismatch
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

/** What a creator reads when an item would lose something on its way into a field. */
val PaperSampleTest by testSuite {
    test("a refused copy names every part up to three, and counts the rest") {
        val lost = List(5) { ItemMismatch(listOf("minecraft:container", "$it"), "Typewriter cannot keep this.") }

        lossy(lost.take(1)).message shouldBe
            "This item cannot be copied exactly. minecraft:container: 0: Typewriter cannot keep this."
        lossy(lost.take(3)).message shouldBe
            "This item cannot be copied exactly. " +
            (0..2).joinToString(" ") { "minecraft:container: $it: Typewriter cannot keep this." }
        lossy(lost).message shouldBe "${lossy(lost.take(3)).message} And 2 more."
    }
}
