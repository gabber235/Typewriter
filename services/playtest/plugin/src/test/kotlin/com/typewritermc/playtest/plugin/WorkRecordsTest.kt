package com.typewritermc.playtest.plugin

import com.typewritermc.playtest.plugin.WorkLedger.Record.Kind
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import java.util.UUID

val WorkRecordsTest by testSuite {
    val player = UUID.fromString("00000000-0000-0000-0000-000000000001")

    /** What each record says of its work and its tick, without its id and its moment. */
    fun WorkLedger.Record.said() = listOf(kind, name, players, running, lastEnded)

    test("work begun between ticks and ended in the next tick records both ticks, under one id") {
        val records = mutableListOf<WorkLedger.Record>()
        val work = WorkLedger(ManualWatch())
        work.recordTo(records::add)
        work.tickEnded(10)

        val chat = work.begin(setOf(player), "chat")
        work.tickStarted(11)
        chat.end()

        records.map { it.said() } shouldContainExactly
            listOf(
                listOf(Kind.TICK_END, "", null, -1, 10),
                listOf(Kind.BEGIN, "chat", setOf(player), -1, 10),
                listOf(Kind.TICK_START, "", null, 11, 10),
                listOf(Kind.END, "chat", setOf(player), 11, 10),
            )
        records[1].id shouldBe records[3].id
    }

    test("parked, scheduled, failed and hung work each record what happened to it, with the tick it happened in") {
        val records = mutableListOf<WorkLedger.Record>()
        val watch = ManualWatch()
        val work = WorkLedger(watch)
        work.tickEnded(10)
        work.recordTo(records::add)

        work.park(setOf(player), "chain ping").end()
        work.schedule(setOf(player), "lookup").failed("refused")
        val slow = work.begin(null, "engine task pong")
        watch.advance(WorkLedger.HUNG_NANOS)
        slow.end()

        records.map { it.kind to it.name } shouldContainExactly
            listOf(
                Kind.PARK to "chain ping",
                Kind.END to "chain ping",
                Kind.SCHEDULE to "lookup",
                Kind.FAIL to "lookup",
                Kind.BEGIN to "engine task pong",
                Kind.HANG to "engine task pong",
                Kind.END to "engine task pong",
            )
    }

    test("a moment no work spans, such as a publication applied, records its tick as work does") {
        val records = mutableListOf<WorkLedger.Record>()
        val work = WorkLedger(ManualWatch())
        work.recordTo(records::add)
        work.tickEnded(10)
        work.tickStarted(11)

        work.note("applied publication p-2", null)

        records.last().said() shouldBe listOf(Kind.NOTE, "applied publication p-2", null, 11, 10)
    }
}
