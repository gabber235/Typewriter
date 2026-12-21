package com.typewritermc.engine.values

import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.runtime.testing.edge
import com.typewritermc.engine.runtime.testing.key
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.sequencePage
import com.typewritermc.events.Context
import com.typewritermc.events.EventContext
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.library.BookPages
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

/** Published entries' formulas evaluate on the engine, over the publication applied now. */
val EngineEvaluationTest by testSuite {
    val alex = protagonist("alex")
    val hello = Context.EMPTY.with(Said(alex, "hello there"))
    val bye = Context.EMPTY.with(Said(alex, "bye"))

    test("a publication moves a page to its new owner without retaining its old chain") {
        fun publication(owner: String) =
            FormulaPublication(
                book("first", Var.Value(true)),
                book("second", Var.Value(true)),
                sequencePage("page", owner),
                edges = listOf(edge(BookPages.id).copy(source = key(owner), target = key("page"))),
            )
        val engine = EngineValues().publish(publication("first"))
        val owners = OwnerChain(key("page").source)
        engine.graph.observe(owners).use {
            engine.graph.read(owners) shouldBe listOf(key("first").source)
            engine.publish(publication("second"))
            engine.graph.read(owners) shouldBe listOf(key("second").source)
        }
    }

    test("an entry's formula reads the event of its context") {
        val values =
            EngineValues().publish(
                FormulaPublication(
                    saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("event.message.indexOf(\"hello\") >= 0"))),
                ),
            )

        values.candidate<EventEntry<Said>>("greeting", hello).condition() shouldBe true
        values.candidate<EventEntry<Said>>("greeting", bye).condition() shouldBe false
    }

    test("an entry's formula reads the protagonist it runs for") {
        val values =
            EngineValues().publish(
                FormulaPublication(
                    saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("protagonist == event.protagonist"))),
                ),
            )

        values.candidate<EventEntry<Said>>("greeting", hello, subject = alex).condition() shouldBe true
        values.candidate<EventEntry<Said>>("greeting", hello, subject = protagonist("sam")).condition() shouldBe false
    }

    test("a formula reads the Definitions it names, and a Definition's formula the Definitions it names") {
        val publication =
            FormulaPublication(
                definition("base", int, Var.Value(3)),
                definition("bonus", int, Var.Computed<Int, DefinitionScope>(formula("base + 1", "base"))),
                saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("bonus * 2 == 8", "bonus"))),
            )

        EngineValues().publish(publication).candidate<EventEntry<Said>>("greeting", hello).condition() shouldBe true
    }

    test("a formula with a problem fails its read with the problem") {
        val values =
            EngineValues().publish(
                FormulaPublication(saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("missing + 1 == 2")))),
            )

        shouldThrow<FormulaReadException> { values.candidate<EventEntry<Said>>("greeting", hello).condition() }.message shouldContain
            "`missing` is unknown"
    }
}
