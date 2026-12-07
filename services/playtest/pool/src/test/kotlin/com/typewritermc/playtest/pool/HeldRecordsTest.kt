package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly

val HeldRecordsTest by testSuite {
    test("before its lease only each player's latest record waits, and the lease sends them") {
        val records = HeldRecords<String>()

        records.perceived("gv-1", "gv-1 tick 1").shouldBeEmpty()
        records.perceived("gv-1", "gv-1 tick 2").shouldBeEmpty()
        records.perceived("gv-2", "gv-2 tick 2").shouldBeEmpty()

        records.leased() shouldContainExactly listOf("gv-1 tick 2", "gv-2 tick 2")
    }

    test("a leased attempt's records reach its session at once") {
        val records = HeldRecords<String>()
        records.leased()

        records.perceived("gv-1", "gv-1 tick 3") shouldContainExactly listOf("gv-1 tick 3")
    }

    test(
        "while its Paper restarts, what a player recorded before it joined the new boot is gone, and every record since its join reaches the session in order once it is back",
    ) {
        val records = HeldRecords<String>()
        records.leased()
        records.killed()
        records.perceived("gv-1", "gv-1 tick 40 of the killed Paper").shouldBeEmpty()
        records.perceived("gv-2", "gv-2 tick 40 of the killed Paper").shouldBeEmpty()

        records.joinedAgain("gv-1")
        records.perceived("gv-1", "gv-1 tick 5").shouldBeEmpty()
        records.joinedAgain("gv-2")
        records.perceived("gv-2", "gv-2 tick 5").shouldBeEmpty()
        records.perceived("gv-1", "gv-1 tick 6").shouldBeEmpty()

        records.restarted() shouldContainExactly listOf("gv-1 tick 5", "gv-2 tick 5", "gv-1 tick 6")
        records.perceived("gv-1", "gv-1 tick 7") shouldContainExactly listOf("gv-1 tick 7")
    }
}
