package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.harness.v1.wire.PlayerEvent.Happened.WorkHung.Limit

val WorkHungTest by testSuite {
    test("hung work names the limit it outlasted: 1 s of running, 20 ticks of a settle, or 10 s of a stimulus") {
        WorkHung("gv-1", "Ledger lookup", 10, Limit.RUNNING).report shouldBe
            "gv-1's work \"Ledger lookup\" began after tick 10 and still ran 1 s later; it was not cancelled."
        WorkHung("gv-1", "chain loop", 10, Limit.SETTLE).report shouldBe
            "gv-1's work \"chain loop\" began after tick 10 and was still not quiet 20 ticks into a settle; " +
            "it was not cancelled, and gv-1 stays out of the pool until its work is quiet."
        WorkHung("gv-1", "rejoin gv-1", 10, Limit.STIMULUS).report shouldBe
            "gv-1's work \"rejoin gv-1\" began after tick 10 and still ran 10 s later, a stimulus's limit; it was not cancelled."
    }
}
