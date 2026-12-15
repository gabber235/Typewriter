package com.typewritermc.region.entries.display

import com.typewritermc.core.entries.Ref
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.tracker.RegionTracker
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.types.shouldBeSameInstanceAs
import io.kotest.matchers.types.shouldNotBeSameInstanceAs
import io.mockk.mockk
import org.bukkit.entity.Player
import java.util.UUID

class GroundCachePoolSpec : FunSpec({
    val carried = RegionDefinitionData(carriers = Ref("vips", AudienceEntry::class))
    val alice = UUID.randomUUID()
    val bob = UUID.randomUUID()

    fun instance() = RegionTracker(mockk<Player>(), carried)

    test("every viewer of a statically placed region shares one cache") {
        val pool = GroundCachePool()
        val tracker = RegionTracker(null, RegionDefinitionData())

        pool.cacheFor(tracker, alice) shouldBeSameInstanceAs pool.cacheFor(tracker, bob)
    }

    test("every viewer of one carried instance shares one cache") {
        val pool = GroundCachePool()
        val tracker = instance()

        pool.cacheFor(tracker, alice) shouldBeSameInstanceAs pool.cacheFor(tracker, bob)
    }

    test("two instances keep separate caches") {
        val pool = GroundCachePool()

        pool.cacheFor(instance(), alice) shouldNotBeSameInstanceAs pool.cacheFor(instance(), alice)
    }

    test("a viewer dependent region keeps a cache per viewer") {
        val pool = GroundCachePool()
        val definition = RegionDefinitionData()

        val forAlice = pool.cacheFor(RegionTracker(mockk<Player>(), definition), alice)
        val forBob = pool.cacheFor(RegionTracker(mockk<Player>(), definition), bob)

        forAlice shouldNotBeSameInstanceAs forBob
    }

    test("an instance keeps its cache while another viewer is still shown it") {
        val pool = GroundCachePool()
        val tracker = instance()
        val cache = pool.cacheFor(tracker, alice)
        pool.cacheFor(tracker, bob)

        pool.forget(alice, tracker)

        pool.cacheFor(tracker, bob) shouldBeSameInstanceAs cache
    }

    test("an instance drops its cache with its last viewer") {
        val pool = GroundCachePool()
        val tracker = instance()
        val cache = pool.cacheFor(tracker, alice)
        pool.cacheFor(tracker, bob)

        pool.forget(alice, tracker)
        pool.forget(bob, tracker)

        pool.cacheFor(tracker, alice) shouldNotBeSameInstanceAs cache
    }

    test("forgetting a viewer releases every instance they were shown") {
        val pool = GroundCachePool()
        val seenByBoth = instance()
        val seenByAlice = instance()
        val shared = pool.cacheFor(seenByBoth, alice)
        pool.cacheFor(seenByBoth, bob)
        val own = pool.cacheFor(seenByAlice, alice)

        pool.forget(alice)

        pool.cacheFor(seenByBoth, bob) shouldBeSameInstanceAs shared
        pool.cacheFor(seenByAlice, alice) shouldNotBeSameInstanceAs own
    }

    test("forgetting a viewer who was never shown an instance keeps its cache") {
        val pool = GroundCachePool()
        val tracker = instance()
        val cache = pool.cacheFor(tracker, alice)

        pool.forget(bob, tracker)
        pool.forget(bob)

        pool.cacheFor(tracker, alice) shouldBeSameInstanceAs cache
    }

    test("forgetting the same viewer again changes nothing") {
        val pool = GroundCachePool()
        val tracker = instance()
        val cache = pool.cacheFor(tracker, alice)
        pool.cacheFor(tracker, bob)

        pool.forget(alice, tracker)
        pool.forget(alice, tracker)
        pool.forget(alice)

        pool.cacheFor(tracker, bob) shouldBeSameInstanceAs cache
    }

    test("the cache of a statically placed region survives forgetting its viewers") {
        val pool = GroundCachePool()
        val tracker = RegionTracker(null, RegionDefinitionData())
        val cache = pool.cacheFor(tracker, alice)

        pool.forget(alice, tracker)
        pool.forget(alice)

        pool.cacheFor(tracker, alice) shouldBeSameInstanceAs cache
    }

    test("clearing drops the cache of every instance") {
        val pool = GroundCachePool()
        val tracker = instance()
        val cache = pool.cacheFor(tracker, alice)

        pool.clear()

        pool.cacheFor(tracker, alice) shouldNotBeSameInstanceAs cache
    }
})
