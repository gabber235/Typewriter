package com.typewritermc.stored

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private val LOBBY = Engine(EngineId("lobby"))
private val SURVIVAL = Engine(EngineId("survival"))

private fun start(
    id: String,
    event: String = "rotate",
    after: Duration = Duration.ZERO,
    server: Engine? = null,
) = WaitingStart(id, ResourceId(event), Instant.fromEpochSeconds(0) + after, server = server)

private fun WaitingStarts.ids() = starts.map { it.id }

/** The starts of what belongs to no server. */
val WaitingStartsTest by testSuite {
    test("a start nobody took for longer than a server needs makes way for the next of its event, and no other does") {
        val waiting =
            listOf(start("first"), start("other", event = "spawn"), start("quick", after = 7.days - 1.seconds))
                .fold(WaitingStarts.NONE) { starts, next -> starts.with(next) { true } }
        waiting.ids() shouldBe listOf("other", "quick")

        waiting.with(start("next", after = 7.days)) { true }.ids() shouldBe listOf("other", "quick", "next")
    }

    test("a start of an event that is no longer published is forgotten") {
        val waiting = WaitingStarts(listOf(start("gone", event = "deleted"), start("other", event = "spawn")))

        waiting.with(start("next")) { it.event.value != "deleted" }.ids() shouldBe listOf("other", "next")
    }

    test("one server takes a start, and only that one can take it again") {
        val rows = mutableMapOf<Place, Any?>(waitingStarts().place to WaitingStarts(listOf(start("a"), start("b"))))

        fun submit(write: GuardedWrite) = WriteEvaluation(rows).evaluate(write).also { rows += it.changes }.refusal

        submit(TakeStarts(listOf("a"), LOBBY)) shouldBe null
        submit(TakeStarts(listOf("a"), LOBBY)) shouldBe null
        submit(TakeStarts(listOf("a", "b"), SURVIVAL)) shouldBe Refused("Another server has this")
        submit(TakeStarts(listOf("gone"), SURVIVAL)) shouldBe Refused("Another server has this")
        rows.values.single() shouldBe WaitingStarts(listOf(start("a", server = LOBBY), start("b")))
    }
}
