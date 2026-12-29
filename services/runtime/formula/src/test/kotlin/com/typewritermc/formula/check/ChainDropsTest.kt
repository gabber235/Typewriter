package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

/** What of its chain the text of an entry's changes drops, before anybody knows a type. */
val ChainDropsTest by testSuite {
    val maker = ResourceId("maker")
    val entry = ResourceId("entry")
    val club = OutputName(maker, "club")

    /** What [source] drops, where `club` is what the entry `maker` gave the chain, also behind the name of that entry. */
    fun dropped(source: String): Map<OutputName, Boolean> {
        val references =
            Regex("\\b(maker|(?<!maker\\.)club)\\b").findAll(source).map { found ->
                val at = TextSpan(found.range.first, found.range.last + 1)
                StoredReference(at, maker, "club".takeIf { found.value == it })
            }
        return StoredFormula(source, references.toList()).droppedOutputs(entry)
    }

    test("what every way through the changes drops is gone after them, however the drop is written") {
        listOf(
            "club.drop()",
            "drop(club)",
            "club?.drop()",
            "maker.club.drop()",
            "coins += 1\nclub.drop()\nlet left = coins",
            "if (coins > 5) club.drop() else drop(club)",
            "if (coins > 5) {\n  coins = 0\n  club.drop()\n} else {\n  club.drop()\n}",
            "let mine = clan else require(false, \"no clan\")\nclub.drop()",
        ).forEach { withClue(it) { dropped(it) shouldBe mapOf(club to true) } }
    }

    test("what only some way drops may still be there") {
        listOf(
            "if (coins > 5) club.drop()",
            "if (coins > 5) coins = 0 else club.drop()",
            "let mine = clan else null\nclub.drop()",
            "[1, 2].forEach { club.drop() }",
        ).forEach { withClue(it) { dropped(it) shouldBe mapOf(club to false) } }
    }

    test("the end of something else takes nothing from the chain") {
        listOf("[1, 2].drop(1)", "club.leader.drop()", "coins += 1", "let drop = club").forEach {
            withClue(it) { dropped(it) shouldBe emptyMap() }
        }
    }

    test("a let the changes drop does not go on, unless its name is of something else by then") {
        val made = OutputName(entry, "made")

        dropped("let made = Party()\nmade.drop()") shouldBe mapOf(made to true)
        dropped("let made = Party()\nif (coins > 5) made.drop()") shouldBe mapOf(made to false)
        dropped("let made = Party()\nmade.drop()\nlet made = Party()") shouldBe emptyMap()
        // The name inside the block is of something else than the one the changes keep.
        dropped("let made = Party()\nif (coins > 5) {\n  let made = clan\n  made.drop()\n}") shouldBe emptyMap()
        dropped("let made = Party()\nlet end(made: Party) = made.drop()") shouldBe emptyMap()
    }
}
