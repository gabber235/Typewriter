package com.typewritermc.playtest.typewriter

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkSubject
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import java.util.UUID

/** Each item of Typewriter's in flight work counts for the Paper players it is for, from its begin to its end. */
val WorkCountingTest by testSuite {
    val player = UUID.fromString("00000000-0000-0000-0000-000000000001")
    val minecraft = WorkSubject("minecraft", player.toString())

    test("an item for a player counts as that player's work until it ends") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        val item = work.begin("engine task join", setOf(minecraft))
        counter.open shouldContainExactly listOf(Counted(setOf(player), "engine task join", kind = WorkCounter.Kind.RUNNING))
        item.end()

        counter.open.shouldBeEmpty()
        counter.failures.shouldBeEmpty()
    }

    test("an item that fails fails the player's work with its cause") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        work.begin("send chat", setOf(minecraft)).failed(IllegalStateException("transport closed"))

        counter.open.shouldBeEmpty()
        counter.failures shouldContainExactly listOf("send chat" to "transport closed")
    }

    test("an item for no subject counts as work for no player in particular") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        work.begin("loader task registrar", null)

        counter.open shouldContainExactly listOf(Counted(null, "loader task registrar", kind = WorkCounter.Kind.RUNNING))
    }

    test("an item only for subjects that are no Minecraft player counts for nobody, and its end changes nothing") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        work.begin("panel save", setOf(WorkSubject("panel", "user-1"))).failed(IllegalStateException("refused"))

        counter.open.shouldBeEmpty()
        counter.failures.shouldBeEmpty()
    }

    test("a parked item counts as parked work of its players, which holds no tick yet keeps them from being quiet") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        val chain = work.begin("chain greet", setOf(minecraft), WorkKind.Parked)
        counter.open shouldContainExactly listOf(Counted(setOf(player), "chain greet", kind = WorkCounter.Kind.PARKED))
        chain.end()

        counter.open.shouldBeEmpty()
    }

    test("a parked item for no subject counts as parked work for no player in particular") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        work.begin("chain tick", null, WorkKind.Parked)

        counter.open shouldContainExactly listOf(Counted(null, "chain tick", kind = WorkCounter.Kind.PARKED))
    }

    test("a stimulus item for no subject, such as a content notice, counts as a stimulus of every claimed player") {
        val counter = RecordedCounter()
        val work = InFlightWork().also { it.observe(WorkCounting(counter)) }

        work.begin("content notice", null, WorkKind.Stimulus)

        counter.open shouldContainExactly listOf(Counted(null, "content notice", kind = WorkCounter.Kind.STIMULUS))
    }
}
