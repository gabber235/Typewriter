package com.typewritermc.engine.values

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.DialogueEntry
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.dialoguePublication
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.greeting
import com.typewritermc.engine.values.testing.maxLineLength
import com.typewritermc.engine.values.testing.minLines
import com.typewritermc.engine.values.testing.spoken
import com.typewritermc.events.Context
import com.typewritermc.formula.Var
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

/** A hot publish is one advance over the values it changed, so only what read a changed value runs again. */
val HotPublishTest by testSuite {
    val said = Context.EMPTY.with(Said(protagonist("alex"), "hi"))

    test("a hot publish reruns only the derives that read a changed value") {
        val values = EngineValues().publish(dialoguePublication(maxLineLength = 12, greeting = "hello"))
        val width = values.derive<DialogueEntry, Int>("dialogue", said) { it.spoken.maxLineLength }
        val greeting = values.derive<DialogueEntry, String>("dialogue", said) { it.greeting }
        values.read(width) shouldBe 12
        values.read(greeting) shouldBe "hello"

        values.publish(dialoguePublication(maxLineLength = 12, greeting = "welcome"))

        values.read(width) shouldBe 12
        values.read(greeting) shouldBe "welcome"
        width.runs shouldBe 1
        greeting.runs shouldBe 2
    }

    test("a derive reading a formula reruns when the formula changes, and not when an unrelated value does") {
        val values = EngineValues().publish(dialoguePublication(minLines = Var.Computed(formula("1 + 1")), maxLineLength = 12))
        val lines = values.derive<DialogueEntry, Int>("dialogue", said) { it.spoken.minLines }
        values.read(lines) shouldBe 2

        values.publish(dialoguePublication(minLines = Var.Computed(formula("1 + 1")), maxLineLength = 30))
        values.read(lines) shouldBe 2
        values.publish(dialoguePublication(minLines = Var.Computed(formula("2 + 2")), maxLineLength = 30))

        values.read(lines) shouldBe 4
        lines.runs shouldBe 2
    }

    test("republishing the same content reruns nothing") {
        val values = EngineValues().publish(dialoguePublication(maxLineLength = 12))
        val width = values.derive<DialogueEntry, Int>("dialogue", said) { it.spoken.maxLineLength }
        values.read(width)

        values.publish(dialoguePublication(maxLineLength = 12))

        values.read(width) shouldBe 12
        width.runs shouldBe 1
    }
}
