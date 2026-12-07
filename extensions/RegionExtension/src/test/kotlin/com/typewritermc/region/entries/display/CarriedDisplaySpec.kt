package com.typewritermc.region.entries.display

import com.typewritermc.core.entries.Ref
import com.typewritermc.engine.paper.TypewriterPaperPlugin
import com.typewritermc.engine.paper.entry.AudienceManager
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.engine.paper.entry.entries.ComputeVar
import com.typewritermc.engine.paper.entry.entries.ConstVar
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.plugin
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.RegionEngine
import com.typewritermc.region.content.RegionEditRegistry
import com.typewritermc.region.data.ResolvedTransform
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.shape.SphereShape
import com.typewritermc.region.tracker.RegionTracker
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.mockk.every
import io.mockk.mockk
import org.bukkit.Location
import org.bukkit.entity.Player
import org.bukkit.plugin.java.JavaPlugin
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import org.mockbukkit.mockbukkit.entity.PlayerMock
import org.mockbukkit.mockbukkit.world.WorldMock
import java.util.UUID

class CarriedDisplaySpec : FunSpec() {
    private lateinit var server: ServerMock
    private lateinit var world: WorldMock
    private lateinit var alice: PlayerMock
    private lateinit var bob: PlayerMock
    private lateinit var carol: PlayerMock
    private lateinit var engine: RegionEngine
    private lateinit var display: RegionBoundaryDisplay

    private val vips = mutableSetOf<UUID>()
    private val vipsRef = Ref("vips", AudienceEntry::class)
    private val rendered = mutableListOf<Pair<String, String?>>()
    private val removed = mutableListOf<Pair<String, String?>>()

    private val bubble = RegionDefinitionData(
        origin = ComputeVar { viewer, _ -> viewer.location.toPosition() },
        shape = SphereShape(2.0),
        carriers = vipsRef,
    )

    private fun location(x: Double, y: Double, z: Double) = Location(world, x, y, z)

    private fun settle() {
        engine.pollCarriers()
        engine.pollCarriers()
    }

    private inner class RecordingDisplay(
        area: BoundaryRenderArea = FullBoundary(),
    ) : RegionBoundaryDisplay(bubble, area, null) {
        override fun renderForPlayer(player: Player, tracker: RegionTracker, transform: ResolvedTransform) {
            rendered += player.name to tracker.viewer?.name
        }

        override fun onInstanceRemoved(player: Player, tracker: RegionTracker) {
            removed += player.name to tracker.viewer?.name
        }
    }

    init {
        beforeSpec {
            server = MockBukkit.mock()
            world = server.addSimpleWorld("carried-display-world")
            startKoin {
                modules(
                    module {
                        single { mockk<PlayerSessionManager>(relaxed = true) }
                        single { mockk<AudienceManager>(relaxed = true) }
                        single<JavaPlugin> { mockk<TypewriterPaperPlugin>(relaxed = true) }
                        single { RegionEditRegistry() }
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
            rendered.clear()
            removed.clear()
            alice.teleport(location(0.0, 64.0, 0.0))
            bob.teleport(location(1.5, 64.0, 0.0))
            carol.teleport(location(3.0, 64.0, 0.0))
            engine = RegionEngine()
            engine.isCarrier = { _, player -> player.uniqueId in vips }
            engine.audiencesLoaded = { true }
            engine.recordRoster(server.onlinePlayers)
            display = RecordingDisplay()
        }

        afterTest { display.dispose() }

        test("a viewer is shown every instance, their own included") {
            vips += alice.uniqueId; vips += carol.uniqueId; settle()
            display.addPlayer(alice); display.tick()
            rendered.toSet() shouldBe setOf(alice.name to alice.name, alice.name to carol.name)
        }

        test("an instance that is gone is no longer drawn") {
            vips += alice.uniqueId; settle(); display.addPlayer(bob); display.tick(); rendered.clear()
            vips -= alice.uniqueId; engine.pollCarriers(); display.tick()
            rendered shouldBe emptyList()
        }

        test("an instance that is gone is cleaned up for every viewer on the next tick") {
            vips += alice.uniqueId; vips += carol.uniqueId; settle()
            display.addPlayer(bob); display.addPlayer(alice); display.tick()
            vips -= carol.uniqueId; engine.pollCarriers(); display.tick()
            removed.toSet() shouldBe setOf(bob.name to carol.name, alice.name to carol.name)
        }

        test("a near render area draws only the instances its window reaches") {
            display = RecordingDisplay(NearBoundary(ConstVar(6.0)))
            carol.teleport(location(30.0, 64.0, 0.0))
            vips += alice.uniqueId; vips += carol.uniqueId; settle()
            display.addPlayer(bob); display.tick()
            rendered shouldBe listOf(bob.name to alice.name)

            carol.teleport(location(3.0, 64.0, 0.0))
            engine.allInstances(bubble, bob).forEach { it.refresh() }
            rendered.clear(); display.tick()
            rendered.toSet() shouldBe setOf(bob.name to alice.name, bob.name to carol.name)

            carol.teleport(location(30.0, 64.0, 0.0))
            engine.allInstances(bubble, bob).forEach { it.refresh() }
            display.tick()
            removed shouldBe listOf(bob.name to carol.name)
        }
    }
}
