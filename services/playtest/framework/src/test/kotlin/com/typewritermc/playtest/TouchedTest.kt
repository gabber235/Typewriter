package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val TouchedTest by testSuite {
    test("a change touches a requirement only by a line in its own lines of its own file, never one of a same named file elsewhere") {
        val touched =
            Touched.read(
                "com/typewritermc/playtest/ToastRequirements.kt 12 60\ncom/typewritermc/playtest/plugin/ToastRequirements.kt 44\n",
            )

        touched.touches(RequirementLines("com/typewritermc/playtest/ToastRequirements.kt", 40..52)) shouldBe false
        touched.touches(RequirementLines("com/typewritermc/playtest/ToastRequirements.kt", 53..70)) shouldBe true
    }

    test("a run without a change touches no requirement") {
        Touched.read("").touches(RequirementLines("com/typewritermc/playtest/ToastRequirements.kt", 40..52)) shouldBe false
    }

    test("a requirement's own code runs from the line that registers it to the line before the next requirement of its file") {
        val sources = RequirementSources()
        val toast = StackTraceElement("com.typewritermc.playtest.ToastRequirementsKt", "invoke", "ToastRequirements.kt", 40)
        val chat = StackTraceElement("com.typewritermc.playtest.ToastRequirementsKt", "invoke", "ToastRequirements.kt", 53)
        val other = StackTraceElement("com.typewritermc.playtest.ChatRequirementsKt", "invoke", "ChatRequirements.kt", 45)

        val lines = listOf(toast, chat, other).map(sources::register)

        lines.map { it() } shouldBe
            listOf(
                RequirementLines("com/typewritermc/playtest/ToastRequirements.kt", 40..52),
                RequirementLines("com/typewritermc/playtest/ToastRequirements.kt", 53..Int.MAX_VALUE),
                RequirementLines("com/typewritermc/playtest/ChatRequirements.kt", 45..Int.MAX_VALUE),
            )
    }
}
