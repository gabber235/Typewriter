package com.typewritermc.engine.minecraft.text

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

/** What a creator hears about tags that a server is too old for. */
val TextFormatsTest by testSuite {
    val older = TextFormatFacts(unknownTags = setOf("sprite", "head"))

    test("a text warns about each tag the server does not know, also inside a hover or an embedded text") {
        tagProblem(RichText("<red>Hi <sprite:block/stone>"), older) shouldBe
            "`<sprite>` shows as plain text, because the server is too old for it."
        tagProblem(RichText("<hover:show_text:'<head:Ann>'>Hi</hover><embed:'<sprite:block/stone>'>"), older) shouldBe
            "`<head>`, `<sprite>` show as plain text, because the server is too old for them."
    }

    test("a text without such a tag is fine, and so is one that only writes it") {
        tagProblem(RichText("<red>Hi"), older) shouldBe null
        tagProblem(RichText("\\<sprite:block/stone>"), older) shouldBe null
        tagProblem(RichText("<click:suggest_command:'<head:Ann>'>Hi"), older) shouldBe null
        tagProblem(RichText("<sprite:block/stone>"), TextFormatFacts(emptySet())) shouldBe null
    }
}
