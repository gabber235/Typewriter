package com.typewritermc.engine.values

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.DialogueEntry
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.Spoken
import com.typewritermc.engine.values.testing.aside
import com.typewritermc.engine.values.testing.choices
import com.typewritermc.engine.values.testing.dialoguePublication
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.maxLineLength
import com.typewritermc.engine.values.testing.minLines
import com.typewritermc.engine.values.testing.spoken
import com.typewritermc.engine.values.testing.text
import com.typewritermc.events.Context
import com.typewritermc.events.EventContext
import com.typewritermc.formula.Var
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** Handlers read entry values through accessors at any depth, and the engine's one entry reader resolves each. */
val EntryReaderTest by testSuite {
    val leave = Context.EMPTY.with(Said(protagonist("alex"), "leave"))

    val minLines = Var.Computed<Int, EventContext<Said>>(formula("2 + 1"))
    val choices = listOf<Var<String, EventContext<Said>>>(Var.Value("stay"), Var.Computed(formula("event.message")))

    test("a candidate reads a formula inside a nested record and inside each record of a list") {
        val candidate = EngineValues().publish(dialoguePublication(minLines, 12, choices)).candidate<DialogueEntry>("dialogue", leave)

        candidate.spoken.minLines shouldBe 3
        candidate.spoken.maxLineLength shouldBe 12
        candidate.choices.map { it.text } shouldContainExactly listOf("stay", "leave")
    }

    test("a triggered step reads a formula inside a nested record and inside each record of a list") {
        val step = EngineValues().publish(dialoguePublication(minLines, 12, choices)).triggered<DialogueEntry>("dialogue", leave)

        step.spoken.minLines shouldBe 3
        step.choices.indices.map { step.choices[it].text } shouldContainExactly listOf("stay", "leave")
    }

    test("a candidate reads an optional record as absent while none is stored and as its scope once one is") {
        EngineValues().publish(dialoguePublication()).candidate<DialogueEntry>("dialogue", leave).aside shouldBe null

        val withAside = EngineValues().publish(dialoguePublication(aside = Spoken(minLines))).candidate<DialogueEntry>("dialogue", leave)
        withAside.aside?.minLines shouldBe 3
    }

    test("a candidate of an earlier publication reads the values of the one applied now") {
        val values = EngineValues().publish(dialoguePublication(maxLineLength = 12))
        val candidate = values.candidate<DialogueEntry>("dialogue", leave)
        values.publish(dialoguePublication(maxLineLength = 20))

        candidate.spoken.maxLineLength shouldBe 20
    }
}
