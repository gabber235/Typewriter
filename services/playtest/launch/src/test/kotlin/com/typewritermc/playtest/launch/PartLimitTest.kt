package com.typewritermc.playtest.launch

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

val PartLimitTest by testSuite {
    test("a game JVM's heap is capped at its kind's size in MiB") {
        mapOf(
            PartLimit.SHARED_PAPER to "-Xmx2576m",
            PartLimit.CLIENT to "-Xmx745m",
            PartLimit.POOL to "-Xmx324m",
        ).forEach { (kind, flag) -> withClue(kind) { kind.heapFlag() shouldBe flag } }
    }
}
