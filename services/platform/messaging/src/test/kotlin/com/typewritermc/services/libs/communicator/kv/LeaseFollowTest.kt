package com.typewritermc.services.libs.communicator.kv

import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.testing.VirtualLeases
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.milliseconds

/**
 * Following a lease bucket on virtual time over memory buckets the bucket contract keeps honest: what a reader learns
 * about the keys under the filters it follows, as the filters change, keys expire and its connection breaks. Timings
 * are [VirtualLeases.SHORT]: refresh 300 ms, live 2 s, a vacancy of 1 s, a retry after 100 ms; an expired key leaves
 * its marker for 1 s.
 */
val LeaseFollowTest by testSuite {
    val vacancy = VirtualLeases.SHORT.vacancy
    val retry = VirtualLeases.SHORT.retry
    val markerTtl = VirtualLeases.MARKER_TTL

    /** The entry of the lease engine-a claimed as its [number]th. */
    fun held(number: Int) =
        LeaseEntry(LeaseState.Held("engine-a", KeyValueStore.Memory.START, "engine-a run", "engine-a claim $number"), "first")

    test("FOLLOW-1 a follow reports each live entry under a filter it opens, then that it caught up with that filter") {
        val leases = VirtualLeases(testScope).apply { createBucket() }
        val a = leases.holder("engine-a")
        listOf("p.1", "p.2", "q.1").forEach { a.claim(it) }
        leases.store.settle()

        val following = leases.reader().follow("p.*")
        leases.store.settle()

        following.changes.filterIsInstance<LeaseChange.Put<String, String>>().map { it.key to it.entry } shouldContainExactly
            listOf("p.1" to held(1), "p.2" to held(2))
        following.changes.last() shouldBe LeaseChange.Caught("p.*")
    }

    test(
        "FOLLOW-2 a filter added opens and reports its keys, and a filter removed closes, after all it reported, and reports nothing more",
    ) {
        val leases = VirtualLeases(testScope).apply { createBucket() }
        val a = leases.holder("engine-a")
        listOf("p.1", "q.1").forEach { a.claim(it) }
        val reader = leases.reader()
        val following = reader.follow("p.*")
        leases.store.settle()
        val before = following.changes.size

        following.filters.value = setOf("q.*")
        leases.store.settle()
        a.claim("p.2")
        leases.store.settle()

        following.since(before).map { (it as? LeaseChange.Put<String, String>)?.key ?: it } shouldContainExactly
            listOf(LeaseChange.Closed("p.*"), LeaseChange.Opened("q.*"), "q.1", LeaseChange.Caught("q.*"))
        reader.buckets.watching shouldContainExactly listOf("q.*")
    }

    test("FOLLOW-3 a key that ends reaches the follow as an expiry with the last entry it held, naming the holder that left it") {
        val leases = VirtualLeases(testScope).apply { createBucket() }
        val a = leases.holder("engine-a")
        a.claim("p.1")
        val following = leases.reader().follow("p.*")
        leases.store.settle()

        a.release("p.1")
        leases.store.advance(vacancy)

        following.changes.last() shouldBe LeaseChange.Expired("p.1", LeaseEntry(LeaseState.Vacant("engine-a"), "first"))
    }

    test("FOLLOW-4 after a reconnect a follow reports each key that ended meanwhile with the last entry it saw, marker kept or not") {
        val leases = VirtualLeases(testScope).apply { createBucket() }
        val a = leases.holder("engine-a")
        listOf("p.1", "p.2").forEach { a.claim(it) }
        val reader = leases.reader()
        val following = reader.follow("p.*")
        leases.store.settle()
        reader.buckets.unreachable = true
        reader.buckets.dropWatches()
        val before = following.changes.size

        a.release("p.1")
        leases.store.advance(vacancy + markerTtl + 1.milliseconds)
        a.release("p.2")
        leases.store.advance(vacancy + 1.milliseconds)
        reader.buckets.unreachable = false
        leases.store.advance(retry)

        following.since(before).toSet() shouldBe
            setOf(LeaseChange.Expired("p.1", held(1)), LeaseChange.Expired("p.2", held(2)), LeaseChange.Caught("p.*"))
        following.changes.last() shouldBe LeaseChange.Caught("p.*")
    }

    test("FOLLOW-5 a reconnect that finds an entry unchanged reports it no second time") {
        val leases = VirtualLeases(testScope).apply { createBucket() }
        leases.write("p.1", "vacant|engine-b|kept".encodeToByteArray(), VirtualLeases.SHORT.ttl * 10)
        val reader = leases.reader()
        val following = reader.follow("p.*")
        leases.store.settle()
        val before = following.changes.size

        reader.buckets.dropWatches()
        leases.store.advance(retry)

        following.since(before) shouldContainExactly listOf(LeaseChange.Caught("p.*"))
    }
}
