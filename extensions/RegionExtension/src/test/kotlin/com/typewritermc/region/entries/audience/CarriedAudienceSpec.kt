package com.typewritermc.region.entries.audience

import com.typewritermc.core.entries.Ref
import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.World
import com.typewritermc.engine.paper.TypewriterPaperPlugin
import com.typewritermc.engine.paper.entry.AudienceManager
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.engine.paper.entry.entries.AudienceFilterEntry
import com.typewritermc.engine.paper.entry.entries.ComputeVar
import com.typewritermc.engine.paper.entry.entries.ConstVar
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.plugin
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.RegionEngine
import com.typewritermc.region.data.DistanceMode
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.shape.SphereShape
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.mockk.every
import io.mockk.mockk
import org.bukkit.Location
import org.bukkit.event.player.PlayerMoveEvent
import org.bukkit.event.player.PlayerTeleportEvent
import org.bukkit.plugin.java.JavaPlugin
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import org.mockbukkit.mockbukkit.entity.PlayerMock
import org.mockbukkit.mockbukkit.world.WorldMock
import java.util.UUID

class CarriedAudienceSpec : FunSpec() {
    private lateinit var server: ServerMock
    private lateinit var world: WorldMock
    private lateinit var alice: PlayerMock
    private lateinit var bob: PlayerMock
    private lateinit var carol: PlayerMock
    private lateinit var engine: RegionEngine

    private val vips = mutableSetOf<UUID>()
    private val vipsRef = Ref("vips", AudienceEntry::class)

    private val bubble = RegionDefinitionData(
        origin = ComputeVar { viewer, _ -> viewer.location.toPosition() },
        shape = SphereShape(2.0),
        carriers = vipsRef,
    )

    private fun location(x: Double, y: Double, z: Double) = Location(world, x, y, z)

    private val room = RegionDefinitionData(
        origin = ConstVar(Position(World(""), 0.0, 64.0, 0.0)),
        shape = SphereShape(2.0),
    )

    private fun position(x: Double) = Position(World(world.uid.toString()), x, 64.0, 0.0, 0f, 0f)

    private fun settle() {
        engine.pollCarriers()
        engine.pollCarriers()
    }

    init {
        beforeSpec {
            server = MockBukkit.mock()
            world = server.addSimpleWorld("carried-audience-world")
            startKoin {
                modules(
                    module {
                        single { mockk<PlayerSessionManager>(relaxed = true) }
                        single { mockk<AudienceManager>(relaxed = true) }
                        single<JavaPlugin> { mockk<TypewriterPaperPlugin>(relaxed = true) }
                        factory { engine }
                    },
                )
            }
            every { plugin.isEnabled } returns true
            alice = server.addPlayer("alice")
            bob = server.addPlayer("bob")
            carol = server.addPlayer("carol")
        }

        afterSpec {
            stopKoin()
            MockBukkit.unmock()
        }

        beforeTest {
            vips.clear()
            alice.teleport(location(0.0, 64.0, 0.0))
            bob.teleport(location(1.5, 64.0, 0.0))
            carol.teleport(location(3.0, 64.0, 0.0))
            engine = RegionEngine()
            engine.isCarrier = { _, player -> player.uniqueId in vips }
            engine.audiencesLoaded = { true }
            engine.recordRoster(server.onlinePlayers)
            vips += alice.uniqueId
            vips += carol.uniqueId
            settle()
        }

        fun filterRef() = mockk<Ref<out AudienceFilterEntry>>(relaxed = true)

        context("in region") {
            lateinit var filter: InRegionAudienceFilter

            beforeTest {
                filter = InRegionAudienceFilter(filterRef(), bubble)
                server.onlinePlayers.forEach(filter::addPlayer)
            }

            afterTest { filter.dispose() }

            test("a player inside two instances stays in the audience after leaving one") {
                filter.filter(bob) shouldBe true
                vips -= alice.uniqueId; engine.pollCarriers()
                filter.filter(bob) shouldBe true
                filter.contains(bob) shouldBe true
                vips -= carol.uniqueId; engine.pollCarriers()
                filter.filter(bob) shouldBe false
                filter.contains(bob) shouldBe false
            }

            test("a player walking into one instance of two enters before their location changes") {
                vips -= carol.uniqueId; engine.pollCarriers()
                bob.teleport(location(10.0, 64.0, 0.0))
                filter.removePlayer(bob); filter.addPlayer(bob)
                filter.contains(bob) shouldBe false
                engine.onMove(PlayerMoveEvent(bob, location(10.0, 64.0, 0.0), location(1.5, 64.0, 0.0)))
                filter.contains(bob) shouldBe true
            }

            test("a player leaving one of two instances by a move stays in the audience") {
                filter.contains(bob) shouldBe true
                engine.onMove(PlayerMoveEvent(bob, location(1.5, 64.0, 0.0), location(3.5, 64.0, 0.0)))
                filter.contains(bob) shouldBe true
                engine.onMove(PlayerMoveEvent(bob, location(3.5, 64.0, 0.0), location(10.0, 64.0, 0.0)))
                filter.contains(bob) shouldBe false
            }

            test("a carrier is not in the audience of their own region") {
                vips -= carol.uniqueId; engine.pollCarriers()
                filter.filter(alice) shouldBe false
            }
        }

        context("boundary proximity") {
            lateinit var filter: BoundaryProximityAudienceFilter

            beforeTest {
                filter = BoundaryProximityAudienceFilter(filterRef(), bubble, ConstVar(1.0), DistanceMode.FULL)
                server.onlinePlayers.forEach(filter::addPlayer)
            }

            afterTest { filter.dispose() }

            test("a player in the band of either instance stays in the audience") {
                bob.teleport(location(1.5, 64.0, 0.0))
                filter.filter(bob) shouldBe true
                vips -= alice.uniqueId; engine.pollCarriers()
                filter.filter(bob) shouldBe true
                vips -= carol.uniqueId; engine.pollCarriers()
                filter.filter(bob) shouldBe false
            }
        }

        context("normal region") {
            lateinit var filter: InRegionAudienceFilter

            beforeTest {
                bob.teleport(location(10.0, 64.0, 0.0))
                val placed = room.copy(origin = ConstVar(position(0.0)))
                filter = InRegionAudienceFilter(filterRef(), placed)
                server.onlinePlayers.forEach(filter::addPlayer)
            }

            afterTest { filter.dispose() }

            test("walking in and out by a move changes the audience before the location does") {
                filter.contains(bob) shouldBe false
                engine.onMove(PlayerMoveEvent(bob, location(10.0, 64.0, 0.0), location(1.0, 64.0, 0.0)))
                filter.contains(bob) shouldBe true
                engine.onMove(PlayerMoveEvent(bob, location(1.0, 64.0, 0.0), location(10.0, 64.0, 0.0)))
                filter.contains(bob) shouldBe false
            }

            test("walking in by a teleport changes the audience before the location does") {
                engine.onTeleport(PlayerTeleportEvent(bob, location(10.0, 64.0, 0.0), location(1.0, 64.0, 0.0)))
                filter.contains(bob) shouldBe true
            }
        }
    }
}
