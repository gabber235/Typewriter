package com.typewritermc.region.entries

import com.typewritermc.core.entries.Ref
import com.typewritermc.engine.paper.TypewriterPaperPlugin
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.engine.paper.entry.entries.ComputeVar
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.RegionEngine
import com.typewritermc.region.data.DistanceMode
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.entries.fact.InRegionCountFact
import com.typewritermc.region.entries.fact.InRegionFact
import com.typewritermc.region.shape.SphereShape
import com.typewritermc.region.tracker.insideAnyInstance
import com.typewritermc.region.tracker.nearestTo
import io.kotest.assertions.assertSoftly
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.doubles.plusOrMinus
import io.kotest.matchers.shouldBe
import io.mockk.mockk
import org.bukkit.Location
import org.bukkit.plugin.java.JavaPlugin
import org.koin.core.context.loadKoinModules
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.core.context.unloadKoinModules
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import org.mockbukkit.mockbukkit.entity.PlayerMock
import org.mockbukkit.mockbukkit.world.WorldMock
import java.util.UUID

class CarriedReadsSpec : FunSpec() {
    private lateinit var server: ServerMock
    private lateinit var world: WorldMock
    private lateinit var alice: PlayerMock
    private lateinit var bob: PlayerMock
    private lateinit var carol: PlayerMock
    private lateinit var engine: RegionEngine

    private val vips = mutableSetOf<UUID>()
    private val bubble = RegionDefinitionData(
        origin = ComputeVar { viewer, _ -> viewer.location.toPosition() },
        shape = SphereShape(2.0),
        carriers = Ref("vips", AudienceEntry::class),
    )

    private fun location(x: Double, y: Double, z: Double) = Location(world, x, y, z)

    private fun settle() {
        engine.pollCarriers()
        engine.pollCarriers()
    }

    init {
        beforeSpec {
            server = MockBukkit.mock()
            world = server.addSimpleWorld("reads-world")
            startKoin {
                modules(
                    module {
                        single { mockk<PlayerSessionManager>(relaxed = true) }
                        single<JavaPlugin> { mockk<TypewriterPaperPlugin>(relaxed = true) }
                    },
                )
            }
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
            bob.teleport(location(1.0, 64.0, 0.0))
            carol.teleport(location(50.0, 64.0, 0.0))
            engine = RegionEngine()
            engine.isCarrier = { _, player -> player.uniqueId in vips }
            engine.audiencesLoaded = { true }
            engine.recordRoster(server.onlinePlayers)
            vips += alice.uniqueId
            vips += carol.uniqueId
            settle()
            loadKoinModules(module { single { engine } })
        }

        afterTest {
            unloadKoinModules(module { single { engine } })
        }

        test("in region fact: the bystander is inside, the carrier is not") {
            assertSoftly {
                InRegionFact(region = bubble).readSinglePlayer(bob).value shouldBe 1
                InRegionFact(region = bubble).readSinglePlayer(alice).value shouldBe 0
            }
        }

        test("count fact reads the same for every reader") {
            InRegionCountFact(region = bubble).readSinglePlayer(alice).value shouldBe 1
            InRegionCountFact(region = bubble).readSinglePlayer(carol).value shouldBe 1
        }

        test("nearestTo picks the closest instance") {
            val (tracker, distance) = engine.instances(bubble, bob).nearestTo(bob.position(), DistanceMode.FULL)!!
            tracker.viewer shouldBe alice
            distance shouldBe (-1.0 plusOrMinus 1e-6)
        }

        test("a carrier has no nearest instance of their own when alone") {
            vips -= carol.uniqueId; engine.pollCarriers()
            engine.instances(bubble, alice).nearestTo(alice.position(), DistanceMode.FULL) shouldBe null
        }

        test("inside any instance is true for the bystander and false for the carrier") {
            insideAnyInstance(engine, bubble, bob) shouldBe true
            insideAnyInstance(engine, bubble, alice) shouldBe false
        }
    }

    private fun PlayerMock.position() = location.toPosition()
}
