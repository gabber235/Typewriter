package com.typewritermc.region.tracker

import com.typewritermc.core.entries.Ref
import com.typewritermc.core.entries.emptyRef
import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.World
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.engine.paper.entry.entries.ComputeVar
import com.typewritermc.engine.paper.entry.entries.ConstVar
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.data.CrossingCause
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.handler.EnterExitHandler
import com.typewritermc.region.shape.CuboidShape
import com.typewritermc.region.shape.SphereShape
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.ints.shouldBeGreaterThan
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.mockk.mockk
import org.bukkit.Location
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import org.mockbukkit.mockbukkit.entity.PlayerMock
import org.mockbukkit.mockbukkit.world.WorldMock

class TrackerSubjectsSpec : FunSpec() {
    private lateinit var server: ServerMock
    private lateinit var world: WorldMock
    private lateinit var alice: PlayerMock
    private lateinit var bob: PlayerMock

    private val vipsRef = Ref("vips", AudienceEntry::class)

    private fun position(x: Double, y: Double, z: Double) =
        Position(World(world.uid.toString()), x, y, z, 0f, 0f)

    private fun carried(includeCarrier: Boolean) = RegionDefinitionData(
        origin = ComputeVar { viewer, _ -> viewer.location.toPosition() },
        shape = SphereShape(2.0),
        carriers = vipsRef,
        includeCarrier = includeCarrier,
    )

    init {
        beforeSpec {
            server = MockBukkit.mock()
            world = server.addSimpleWorld("subjects-world")
            startKoin {
                modules(module { single { mockk<PlayerSessionManager>(relaxed = true) } })
            }
            alice = server.addPlayer("alice")
            bob = server.addPlayer("bob")
            alice.teleport(Location(world, 0.0, 64.0, 0.0))
            bob.teleport(Location(world, 1.0, 64.0, 0.0))
        }

        afterSpec {
            stopKoin()
            MockBukkit.unmock()
        }

        test("a body read answers the same whether or not the bounding box rejects the player") {
            val slab = RegionDefinitionData(
                origin = ConstVar(position(0.0, 64.0, 0.0)),
                yaw = ConstVar(35f),
                pitch = ConstVar(20f),
                roll = ConstVar(55f),
                shape = CuboidShape(halfX = 3.0, halfY = 1.0, halfZ = 3.0),
            )
            val tracker = RegionTracker(null, slab).also { it.refresh() }
            val aabb = tracker.cachedAabb.shouldNotBeNull()
            var inside = 0
            var rejected = 0
            for (x in -16..16) for (y in -14..14) for (z in -16..16) {
                bob.teleport(Location(world, x * 0.5, 64.0 + y * 0.5, z * 0.5))
                val expected = tracker.hitboxDistance(bob).shouldNotBeNull() <= 0.0
                tracker.isInside(bob) shouldBe expected
                if (expected) inside++
                if (!aabb.reachableBy(PlayerBody.of(bob))) rejected++
            }
            inside shouldBeGreaterThan 0
            rejected shouldBeGreaterThan 0
            bob.teleport(Location(world, 1.0, 64.0, 0.0))
        }

        test("a carried tracker classifies everyone but its carrier") {
            val tracker = RegionTracker(alice, carried(includeCarrier = false)).also { it.refresh() }
            tracker.subjects shouldBe Subjects.EVERYONE_BUT_VIEWER
            tracker.carrier shouldBe alice
            tracker.classifies(alice) shouldBe false
            tracker.classifies(bob) shouldBe true
            tracker.isInside(alice) shouldBe false
            tracker.hitboxDistance(alice) shouldBe null
            tracker.isInside(bob) shouldBe true
            tracker.countInside(listOf(alice, bob)) shouldBe 1
        }

        test("includeCarrier makes the carrier a subject") {
            val tracker = RegionTracker(alice, carried(includeCarrier = true)).also { it.refresh() }
            tracker.subjects shouldBe Subjects.EVERYONE
            tracker.isInside(alice) shouldBe true
        }

        test("a viewer placed tracker still classifies only its viewer") {
            val tracker = RegionTracker(alice, carried(includeCarrier = false).copy(carriers = emptyRef()))
            tracker.subjects shouldBe Subjects.ONLY_VIEWER
            tracker.carrier shouldBe null
            tracker.classifies(bob) shouldBe false
        }

        test("a viewer placed tracker still answers reads for other players") {
            val tracker = RegionTracker(alice, carried(includeCarrier = false).copy(carriers = emptyRef()))
            tracker.refresh()
            tracker.classifies(bob) shouldBe false
            tracker.isInside(bob) shouldBe true
            tracker.hitboxDistance(bob) shouldNotBe null
            tracker.countInside(listOf(alice, bob)) shouldBe 2
        }

        test("a carried tracker with constant placement is dynamic") {
            val definition = RegionDefinitionData(origin = ConstVar(position(0.0, 64.0, 0.0)), carriers = vipsRef)
            RegionTracker(alice, definition).tier shouldBe Tier.Dynamic
        }

        test("a player tracked handler only hears its own player") {
            val tracker = RegionTracker(
                null,
                RegionDefinitionData(origin = ConstVar(position(0.0, 64.0, 0.0)), shape = SphereShape(2.0)),
            )
            tracker.refresh()
            val heard = mutableListOf<String>()
            tracker.attach(
                EnterExitHandler("a", tracked = alice.uniqueId, onEnter = { p, _, _ -> heard += "a:${p.name}"; false })
            )
            tracker.attach(EnterExitHandler("all", onEnter = { p, _, _ -> heard += "all:${p.name}"; false }))
            tracker.dispatch(bob, position(0.0, 64.0, 0.0), CrossingCause.PLAYER_MOVED, null)
            heard shouldBe listOf("all:${bob.name}")
            tracker.hasMember(bob) shouldBe true
            tracker.hasMember(alice) shouldBe false
        }
    }
}
