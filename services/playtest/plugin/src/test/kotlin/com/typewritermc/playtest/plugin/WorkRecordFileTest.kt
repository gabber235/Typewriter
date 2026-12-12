package com.typewritermc.playtest.plugin

import com.typewritermc.playtest.plugin.WorkLedger.Record
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.nio.file.Files
import java.util.UUID

val WorkRecordFileTest by testSuite {
    test("each record becomes one JSON line, in order, with its work's players and ticks") {
        val file = Files.createTempDirectory("records").resolve("paper-work.jsonl")
        val player = UUID.fromString("00000000-0000-0000-0000-000000000001")

        WorkRecordFile.open(file).use { records ->
            records.accept(Record(Record.Kind.BEGIN, 7, "chain \"ping\"", setOf(player), -1, 10, 1_500))
            records.accept(Record(Record.Kind.TICK_START, 0, "", null, 11, 10, 2_000))
        }

        Files.readAllLines(file) shouldBe
            listOf(
                """{"kind":"BEGIN","id":7,"name":"chain \"ping\"","players":["$player"],"running":-1,"lastEnded":10,"nanos":1500}""",
                """{"kind":"TICK_START","id":0,"name":"","players":null,"running":11,"lastEnded":10,"nanos":2000}""",
            )
    }
}
