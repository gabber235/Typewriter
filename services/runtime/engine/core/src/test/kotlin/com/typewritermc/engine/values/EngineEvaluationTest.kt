package com.typewritermc.engine.values

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.DialogueEntry
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.TallyEntry
import com.typewritermc.engine.values.testing.WithdrawableFormulas
import com.typewritermc.engine.values.testing.count
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.openingPublication
import com.typewritermc.engine.values.testing.opens
import com.typewritermc.engine.values.testing.tallyEntry
import com.typewritermc.engine.values.testing.total
import com.typewritermc.events.Context
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

/** Published entries' formulas evaluate on the engine, over the publication applied now. */
val EngineEvaluationTest by testSuite {
    val alex = protagonist("alex")
    val hello = Context.EMPTY.with(Said(alex, "hello there"))
    val bye = Context.EMPTY.with(Said(alex, "bye"))

    test("an entry's formula reads the event of its context") {
        val values = EngineValues().publish(openingPublication("event.message.indexOf(\"hello\") >= 0"))

        values.candidate<DialogueEntry>("greeting", hello).opens shouldBe true
        values.candidate<DialogueEntry>("greeting", bye).opens shouldBe false
    }

    test("an entry's formula reads the protagonist it runs for") {
        val values = EngineValues().publish(openingPublication("protagonist == event.protagonist"))

        values.candidate<DialogueEntry>("greeting", hello, subject = alex).opens shouldBe true
        values.candidate<DialogueEntry>("greeting", hello, subject = protagonist("sam")).opens shouldBe false
    }

    test("a formula reads the Definitions it names, and a Definition's formula the Definitions it names") {
        val publication =
            FormulaPublication(
                definition("base", int, Var.Value(3)),
                definition("bonus", int, Var.Computed<Int, DefinitionScope>(formula("base + 1", "base"))),
                tallyEntry("tally", count = Var.Computed(formula("bonus * 2", "bonus")), total = Var.Value(0L)),
            )

        EngineValues().publish(publication).candidate<TallyEntry>("tally", hello).count shouldBe 8
    }

    test("two formula fields with the same text each read as their own field") {
        val publication = FormulaPublication(tallyEntry("tally", count = Var.Computed(formula("7")), total = Var.Computed(formula("7"))))
        val tally = EngineValues().publish(publication).candidate<TallyEntry>("tally", hello)

        tally.count shouldBe 7
        tally.total shouldBe 7L
    }

    test("a formula with a problem fails its read with the problem") {
        val publication = FormulaPublication(tallyEntry("tally", count = Var.Computed(formula("missing + 1")), total = Var.Value(0L)))
        val tally = EngineValues().publish(publication).candidate<TallyEntry>("tally", hello)

        shouldThrow<FormulaReadException> { tally.count }.message shouldContain "`missing` is unknown"
    }

    test("a publication checks each formula once, not on every read") {
        val withdrawable = WithdrawableFormulas()
        val publication = openingPublication("event.message.indexOf(\"hello\") >= 0")
        val values = EngineValues().publish(publication, withdrawable.formulas)
        values.candidate<DialogueEntry>("greeting", hello).opens shouldBe true

        withdrawable.withdrawn = setOf("indexOf")

        values.candidate<DialogueEntry>("greeting", bye).opens shouldBe false
        shouldThrow<FormulaReadException> {
            EngineValues().publish(publication, withdrawable.formulas).candidate<DialogueEntry>("greeting", bye).opens
        }.message shouldContain "indexOf"
    }
}
