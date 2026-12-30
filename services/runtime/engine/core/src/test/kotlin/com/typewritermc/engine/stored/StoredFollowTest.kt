package com.typewritermc.engine.stored

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.stored.StoredOutcome
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID

val StoredFollowTest by testSuite {
    test("renewal and demand growth preserve covered warm answers while pushes continue") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(stream, 1, mapOf("coins" to 10), 0), 0)
        val renewal = follow.begin(setOf("coins", "quest"))
        follow.ready shouldBe true
        follow.coveredDemand shouldBe setOf("coins")
        follow.push(StoredBatch(stream, 2, mapOf("coins" to 11), 0), 1)
        follow.values["coins"] shouldBe 11
        follow.install(renewal, StoredSnapshot(stream, 1, mapOf("coins" to 10, "quest" to 1), 0), 2) shouldBe true
        follow.values shouldBe mapOf("coins" to 11, "quest" to 1)
        follow.coveredDemand shouldBe setOf("coins", "quest")
        follow.ready shouldBe true
        follow.invalidate()
        follow.ready shouldBe false
    }

    test("a push concurrent with the snapshot is buffered and never applies twice") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        val request = follow.begin(setOf("coins"))
        val batch = StoredBatch(stream, 2, mapOf("coins" to 12), 1, seen = 8)
        follow.push(batch, 0) shouldBe BatchAcceptance.Buffered
        follow.install(request, StoredSnapshot(stream, 1, mapOf("coins" to 10), 0, seen = 7), 0) shouldBe true
        follow.values shouldBe mapOf("coins" to 12)
        follow.coveredThrough shouldBe 1
        follow.coveredSeen shouldBe 8
        follow.push(batch, 1) shouldBe BatchAcceptance.Duplicate
    }

    test("a replacement snapshot cannot restore an older committed answer") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        val first = follow.begin(setOf("coins"))
        follow.install(first, StoredSnapshot(stream, 7, mapOf("coins" to 12), 2), 0)
        val replacement = follow.begin(setOf("coins"))
        follow.install(replacement, StoredSnapshot(stream, 6, mapOf("coins" to 9), 1), 1) shouldBe false
        follow.ready shouldBe false
        follow.values shouldBe mapOf("coins" to 12)
    }

    test("a new changed stream cannot forget this engine's already decided prefix") {
        val follow = StoredFollow<String, Int>()
        val first = follow.begin(setOf("coins"))
        follow.install(first, StoredSnapshot(UUID.randomUUID(), 7, mapOf("coins" to 12), 2), 0)
        follow.invalidate()
        val replacement = follow.begin(setOf("coins"))
        follow.install(replacement, StoredSnapshot(UUID.randomUUID(), 1, mapOf("coins" to 12), 1), 1) shouldBe false
        follow.ready shouldBe false
        follow.coveredThrough shouldBe 2
    }

    test("renewing a follow discards delayed pushes from the previous stream and keeps the new stream") {
        val previous = UUID.randomUUID()
        val renewed = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(previous, 7, mapOf("coins" to 12), 2), 0)
        val request = follow.begin(setOf("coins"))
        follow.push(StoredBatch(previous, 8, mapOf("coins" to 13), 2), 1)
        follow.push(StoredBatch(renewed, 1, mapOf("coins" to 15), 2), 2)
        follow.install(request, StoredSnapshot(renewed, 0, mapOf("coins" to 14), 2), 3) shouldBe true
        follow.values shouldBe mapOf("coins" to 15)
    }

    test("five second heartbeats tolerate scheduling jitter and silence becomes pending after fifteen seconds") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(stream, 0, emptyMap(), 0), 0)
        follow.checkHeartbeat(5_000_000_001)
        follow.ready shouldBe true
        for ((index, time) in listOf(6_000_000_000L, 11_000_000_000L, 16_000_000_000L).withIndex()) {
            follow.push(StoredBatch(stream, index + 1L, emptyMap(), 0), time)
            follow.checkHeartbeat(time + 5_000_000_001)
            follow.ready shouldBe true
        }
        follow.checkHeartbeat(31_000_000_000)
        follow.ready shouldBe false
    }

    test("a gap requires reload and an old request cannot replace newer demand") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        val old = follow.begin(setOf("coins"))
        follow.install(old, StoredSnapshot(stream, 4, mapOf("coins" to 8), 0), 0)
        follow.push(StoredBatch(stream, 6, mapOf("coins" to 12), 0), 2)
        follow.ready shouldBe false
        follow.values shouldBe mapOf("coins" to 8)
        val current = follow.begin(setOf("coins", "quest"))
        follow.install(old, StoredSnapshot(stream, 7, mapOf("coins" to 90), 0), 3) shouldBe false
        follow.install(current, StoredSnapshot(stream, 7, mapOf("coins" to 12, "quest" to 1), 0), 3) shouldBe true
        follow.values shouldBe mapOf("coins" to 12, "quest" to 1)
    }

    test("an outcome is told once, with the step that covers it, whichever stream brought it") {
        val stream = UUID.randomUUID()
        val next = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        val step = StoredBatch(stream, 1, mapOf("coins" to 11), 0, listOf(outcome(1)))
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(stream, 0, emptyMap(), 0), 0)
        follow.push(step, 1)
        follow.takeOutcomes() shouldBe listOf(outcome(1))
        follow.push(step, 1) shouldBe BatchAcceptance.Duplicate
        follow.takeOutcomes() shouldBe emptyList()

        val renewal = follow.begin(setOf("coins"))
        follow.push(StoredBatch(stream, 2, emptyMap(), 0, listOf(outcome(2))), 2)
        follow.push(StoredBatch(next, 1, mapOf("coins" to 13), 0, listOf(outcome(3))), 2)
        follow.takeOutcomes() shouldBe listOf(outcome(2))
        follow.install(renewal, StoredSnapshot(next, 0, mapOf("coins" to 12), 0), 3)
        follow.values shouldBe mapOf("coins" to 13)
        follow.takeOutcomes() shouldBe listOf(outcome(3))
    }

    test("an outcome that arrives while the stream is broken is told with the snapshot that covers it, once") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        val late = StoredBatch<String, Int>(stream, 2, emptyMap(), 0, listOf(outcome(2)))
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(stream, 0, emptyMap(), 0), 0)
        follow.push(late, 1) shouldBe BatchAcceptance.Reload
        follow.takeOutcomes() shouldBe emptyList()
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(UUID.randomUUID(), 0, emptyMap(), 0), 2)
        follow.takeOutcomes() shouldBe listOf(outcome(2))
        follow.push(late, 3)
        follow.install(follow.begin(setOf("coins")), StoredSnapshot(UUID.randomUUID(), 0, emptyMap(), 0), 4)
        follow.takeOutcomes() shouldBe emptyList()
    }

    test("demand that changes while a stream installs keeps the outcomes that stream already told") {
        val abandoned = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        follow.begin(setOf("coins"))
        follow.push(StoredBatch(abandoned, 1, mapOf("coins" to 11), 0, listOf(outcome(1))), 0)
        val current = follow.begin(setOf("coins", "quest"))
        follow.takeOutcomes() shouldBe emptyList()
        follow.install(current, StoredSnapshot(UUID.randomUUID(), 0, mapOf("coins" to 11), 0), 1) shouldBe true
        follow.takeOutcomes() shouldBe listOf(outcome(1))
    }
}

private fun outcome(change: Long) =
    StoredOutcome(
        change = change,
        entry = ResourceId(value = "entry"),
        owner = DataValue.NULL,
        refused = null,
        given = emptyList(),
        path = InstancePath(segments = emptyList()),
    )
