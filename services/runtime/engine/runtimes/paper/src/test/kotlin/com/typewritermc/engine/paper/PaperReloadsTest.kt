package com.typewritermc.engine.paper

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first

val PaperReloadsTest by testSuite {
    test("what was read while the server reloaded is thrown away and read again") {
        val reloads = MutableStateFlow(0)
        var reads = 0

        val report =
            reloads
                .settled {
                    reads++
                    val before = reloads.value
                    if (reads == 1) reloads.value++
                    before to reloads.value
                }.first()

        report shouldBe (1 to 1)
        reads shouldBe 2
    }
}
