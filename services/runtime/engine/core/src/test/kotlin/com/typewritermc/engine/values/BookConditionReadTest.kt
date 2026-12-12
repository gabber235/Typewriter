package com.typewritermc.engine.values

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.pending
import com.typewritermc.formula.Var
import com.typewritermc.library.BookContext
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

/** A book's condition that has no answer yet is told apart from one that fails to evaluate. */
val BookConditionReadTest by testSuite {
    val sam = protagonist("sam")
    val samOnly = Var.Computed<Boolean, BookContext>(formula("protagonist.principal.id == \"sam\""))
    val publication = FormulaPublication(book("quests", samOnly), book("broken", Var.Computed(formula("missing"))))

    test("a condition not loaded yet fails its read until it arrives, while one that fails to evaluate reads false") {
        val values = EngineValues().publish(publication.pending("quests"))

        shouldThrow<NotLoaded> { values.graph.read(BookApplies(ResourceId("quests"), sam)) }
        values.graph.read(BookApplies(ResourceId("broken"), sam)) shouldBe false

        values.publish(publication)

        values.graph.read(BookApplies(ResourceId("quests"), sam)) shouldBe true
    }
}
