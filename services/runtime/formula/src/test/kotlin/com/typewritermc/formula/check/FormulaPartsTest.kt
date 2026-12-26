package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.refType
import com.typewritermc.formula.testing.reward
import com.typewritermc.formula.testing.smithType
import com.typewritermc.formula.testing.string
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

/** What each part of a formula is, as an editor tells a creator who points at it. */
val FormulaPartsTest by testSuite {
    val chat = ResourceId("chat")
    val passing =
        object : FormulaEnvironment by CheckerWorld() {
            override fun outputs(): List<FormulaOutput> = listOf(FormulaOutput(OutputName(chat, "event"), reward, always = true))
        }

    /** The innermost part around the first [text] of [source], as an editor picks it. */
    fun part(
        source: String,
        text: String,
        world: FormulaEnvironment = CheckerWorld(),
    ): FormulaPart? {
        val at = source.indexOf(text)
        val around = check(source, null, world).parts().filter { it.span.start <= at && at + text.length <= it.span.end }
        return around.minByOrNull { it.span.end - it.span.start }
    }

    test("a name, a member and an operator each say the type they give") {
        part("smith.name.length", "smith")?.type shouldBe shown(refType(smithType))
        part("smith.name.length", "name") shouldBe FormulaPart(TextSpan(0, 10), "String")
        part("level + 1", "+") shouldBe FormulaPart(TextSpan(0, 9), "Int")
    }

    test("a part of a text's hole stands where it is written") {
        part("\"Hi \$level!\"", "level") shouldBe FormulaPart(TextSpan(5, 10), "Int")
    }

    test("what an entry gave says which entry, also where only a field of it is named") {
        part("event.gold", "event", passing) shouldBe FormulaPart(TextSpan(0, 5), "Reward", chat)
        part("gold", "gold", passing) shouldBe FormulaPart(TextSpan(0, 4), "Int", chat)
    }

    test("a part that did not check says nothing, and the parts around it still do") {
        part("nothing_here", "nothing_here") shouldBe null
        check("smith.nothing", string).parts() shouldBe emptyList()
        part("level + nothing_here", "level")?.type shouldBe "Int"
    }

    test("what is written beside a mistake keeps its type, wherever the two stand together") {
        listOf(
            "nothing_here + level",
            "level < nothing_here",
            "level == \"three\"",
            "level + true",
            "bonus(level, nothing_here)",
            "nothing_here(level)",
            "[level, nothing_here]",
            "\"\$level and \$nothing_here\"",
        ).forEach { source ->
            withClue(source) { part(source, "level")?.type shouldBe "Int" }
        }
    }

    test("the subject a when keeps for its patterns is no part of its own") {
        val parts = check("when (level) { 1 -> 2\n else -> 3 }", int).parts()

        parts.filter { it.span == TextSpan(6, 11) } shouldBe listOf(FormulaPart(TextSpan(6, 11), "Int"))
    }
}
