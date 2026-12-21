package com.typewritermc.engine.stored

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.UUID

val StoredFollowTest by testSuite {
    test("a push concurrent with the snapshot is buffered and never applies twice") {
        val stream = UUID.randomUUID()
        val follow = StoredFollow<String, Int>()
        val request = follow.begin(setOf("coins"))
        follow.push(StoredBatch(stream, 2, mapOf("coins" to 12), 1), 0)
        follow.install(request, StoredSnapshot(stream, 1, mapOf("coins" to 10), 0), 0) shouldBe true
        follow.values shouldBe mapOf("coins" to 12)
        follow.coveredThrough shouldBe 1
        follow.push(StoredBatch(stream, 2, mapOf("coins" to 12), 1), 1)
        follow.values shouldBe mapOf("coins" to 12)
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

    test("gaps and a missed heartbeat require reload and an old request cannot replace newer demand") {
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
        follow.checkHeartbeat(5_000_000_004)
        follow.ready shouldBe false
        follow.values shouldBe mapOf("coins" to 12, "quest" to 1)
    }
}
