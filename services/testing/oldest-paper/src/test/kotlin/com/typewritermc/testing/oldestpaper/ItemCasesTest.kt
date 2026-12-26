package com.typewritermc.testing.oldestpaper

import com.typewritermc.engine.minecraft.item.GameVersion
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty

val ItemCasesTest by testSuite {
    test("every item the oldest server must keep only uses what that release has") {
        for ((name, item) in KEPT_ITEMS) {
            withClue(name) { item.mismatches(GameVersion(1, 21, 4)).shouldBeEmpty() }
        }
    }
}
