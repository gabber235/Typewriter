package com.typewritermc.testing.oldestpaper

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val CheckReportTest by testSuite {
    test("each check is one line, whatever its problems hold") {
        val checked = listOf(Checked("a held item", emptyList()), Checked("a ticket", listOf("it said\n\tno", "it lost its name")))

        checked.report() shouldBe "passed\ta held item\nfailed\ta ticket\tit said no; it lost its name\n"
    }

    test("a check with many problems says how many it leaves out") {
        val checked = listOf(Checked("every type", List(MAX_PROBLEMS + 2) { "type $it" }))

        checked.report() shouldBe "failed\tevery type\t${List(MAX_PROBLEMS) { "type $it" }.joinToString("; ")}; and 2 more\n"
    }
}
