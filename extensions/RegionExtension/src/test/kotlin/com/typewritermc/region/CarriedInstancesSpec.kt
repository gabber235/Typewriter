package com.typewritermc.region

import com.typewritermc.core.entries.Ref
import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.World
import com.typewritermc.engine.paper.TypewriterPaperPlugin
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.engine.paper.entry.entries.ComputeVar
import com.typewritermc.engine.paper.entry.entries.ConstVar
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.logger
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.handler.EnterExitHandler
import com.typewritermc.region.shape.SphereShape
import com.typewritermc.region.tracker.TrackerKey
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeSameInstanceAs
import io.kotest.matchers.types.shouldNotBeSameInstanceAs
import io.mockk.clearMocks
import io.mockk.mockk
import io.mockk.verify
import net.kyori.adventure.text.Component
import org.bukkit.Location
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.plugin.java.JavaPlugin
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import org.mockbukkit.mockbukkit.entity.PlayerMock
import org.mockbukkit.mockbukkit.world.WorldMock
import java.util.UUID

class CarriedInstancesSpec : FunSpec() {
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

    private fun position(x: Double, y: Double, z: Double) =
        Position(World(world.uid.toString()), x, y, z, 0f, 0f)

    init {
        beforeSpec {
            server = MockBukkit.mock()
            world = server.addSimpleWorld("carried-world")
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
            alice.teleport(Location(world, 0.0, 64.0, 0.0))
            bob.teleport(Location(world, 1.0, 64.0, 0.0))
            carol.teleport(Location(world, 50.0, 64.0, 0.0))
        }

        afterSpec {
            stopKoin()
            MockBukkit.unmock()
        }

        beforeTest {
            vips.clear()
            engine = RegionEngine()
            engine.isCarrier = { _, player -> player.uniqueId in vips }
            engine.carrierAudienceReady = { true }
            engine.recordRoster(server.onlinePlayers)
        }

        test("a carrier gets one instance and loses it when they stop being one") {
            engine.allInstances(bubble, bob) shouldBe emptyList()
            vips += alice.uniqueId
            engine.pollCarriers()
            engine.allInstances(bubble, bob).map { it.viewer } shouldBe listOf(alice)
            vips -= alice.uniqueId
            engine.pollCarriers()
            engine.allInstances(bubble, bob) shouldBe emptyList()
        }

        test("the read form leaves out the reader's own instance") {
            vips += alice.uniqueId
            engine.allInstances(bubble, bob)
            engine.pollCarriers()
            engine.instances(bubble, alice) shouldBe emptyList()
            engine.instances(bubble, bob).single().isInside(bob) shouldBe true

            val includingCarrier = bubble.copy(includeCarrier = true)
            engine.instances(includingCarrier, alice).map { it.viewer } shouldBe listOf(alice)
        }

        test("a definition is reconciled on its first use") {
            vips += alice.uniqueId
            engine.allInstances(bubble, bob).map { it.viewer } shouldBe listOf(alice)
        }

        test("nothing is created while the carrier audience is not ready") {
            engine.carrierAudienceReady = { false }
            vips += alice.uniqueId
            engine.allInstances(bubble, bob)
            engine.pollCarriers()
            engine.onJoined(PlayerJoinEvent(alice, Component.empty()))
            engine.allInstances(bubble, bob) shouldBe emptyList()
        }

        test("a poll removes nothing while the carrier audience is not ready") {
            vips += alice.uniqueId
            val left = mutableListOf<String>()
            engine.observeInstances(bubble, null) {
                EnterExitHandler(owner = "test", onLeave = { player, _, _ -> left += player.name; false })
            }
            val instance = engine.allInstances(bubble, bob).single()

            engine.carrierAudienceReady = { false }
            vips -= alice.uniqueId
            engine.pollCarriers()
            engine.allInstances(bubble, bob) shouldBe listOf(instance)
            left shouldBe emptyList()
        }

        test("a carrier that flickers ends with one instance") {
            engine.allInstances(bubble, bob)
            repeat(5) {
                vips += alice.uniqueId
                engine.pollCarriers()
                vips -= alice.uniqueId
                engine.pollCarriers()
            }
            vips += alice.uniqueId
            engine.pollCarriers()
            engine.pollCarriers()
            engine.allInstances(bubble, bob).size shouldBe 1
        }

        test("a carrier whose placement throws gets no instance and the others keep theirs") {
            val broken = bubble.copy(
                origin = ComputeVar { viewer, _ ->
                    if (viewer == alice) error("boom") else viewer.location.toPosition()
                },
            )
            vips += alice.uniqueId
            vips += carol.uniqueId
            clearMocks(logger, answers = false)
            engine.allInstances(broken, bob)
            engine.pollCarriers()
            engine.pollCarriers()
            engine.allInstances(broken, bob).map { it.viewer } shouldBe listOf(carol)
            verify(exactly = 1) { logger.severe(match<String> { it.endsWith("could not resolve its placement:") }) }
        }

        test("the instances of a definition share one shape") {
            vips += alice.uniqueId
            vips += carol.uniqueId
            val (first, second) = engine.allInstances(bubble, bob)
            first.shape shouldBeSameInstanceAs second.shape
        }

        test("an instance stays when its last handler detaches") {
            vips += alice.uniqueId
            val instance = engine.allInstances(bubble, bob).single()
            val handler = EnterExitHandler(owner = "test")
            instance.attach(handler)
            engine.detach(TrackerKey(bubble, alice.uniqueId), handler)
            engine.pollCarriers()
            engine.allInstances(bubble, bob).single() shouldBeSameInstanceAs instance
            engine.instancesAt(bubble, position(0.5, 64.0, 0.0)) shouldBe listOf(instance)
        }

        test("the single tracker forms create nothing for a carried region") {
            vips += alice.uniqueId
            vips += carol.uniqueId
            engine.observe(bubble, alice, EnterExitHandler(owner = "test")) shouldBe null
            engine.query(bubble, alice) shouldBe null
            engine.registeredTracker(bubble, alice) shouldBe null

            val instances = engine.allInstances(bubble, bob)
            instances.map { it.viewer }.toSet() shouldBe setOf(alice, carol)
            instances[0].shape shouldBeSameInstanceAs instances[1].shape

            engine.observe(bubble, bob, EnterExitHandler(owner = "test")) shouldBe null
            engine.query(bubble, bob) shouldBe null
            engine.pollCarriers()
            engine.allInstances(bubble, bob) shouldBe instances
        }

        test("dropping the carried sets starts a definition from a fresh set") {
            vips += alice.uniqueId
            val before = engine.allInstances(bubble, bob).single()
            engine.dropCarriedSets()
            before.isRegistered shouldBe false
            engine.instancesAt(bubble, position(0.5, 64.0, 0.0)) shouldBe emptyList()

            val after = engine.allInstances(bubble, bob).single()
            after shouldNotBeSameInstanceAs before
            after.viewer shouldBe alice
            engine.instancesAt(bubble, position(0.5, 64.0, 0.0)) shouldBe listOf(after)
        }

        test("a joining carrier gets an instance at once") {
            engine.allInstances(bubble, bob)
            vips += alice.uniqueId
            engine.onJoined(PlayerJoinEvent(alice, Component.empty()))
            engine.allInstances(bubble, bob).map { it.viewer } shouldBe listOf(alice)
        }

        test("a quitting carrier's instance is removed") {
            vips += alice.uniqueId
            engine.allInstances(bubble, bob).size shouldBe 1
            engine.onQuit(PlayerQuitEvent(alice, Component.empty(), PlayerQuitEvent.QuitReason.DISCONNECTED))
            engine.allInstances(bubble, bob) shouldBe emptyList()
            engine.instancesAt(bubble, position(0.5, 64.0, 0.0)) shouldBe emptyList()
        }

        test("shutdown removes every instance") {
            vips += alice.uniqueId
            engine.allInstances(bubble, bob).size shouldBe 1
            engine.shutdown()
            engine.instancesAt(bubble, position(0.5, 64.0, 0.0)) shouldBe emptyList()
            vips.clear()
            engine.allInstances(bubble, bob) shouldBe emptyList()
        }

        test("instancesAt finds the instances covering a position") {
            vips += alice.uniqueId
            vips += carol.uniqueId
            engine.allInstances(bubble, bob)
            engine.instancesAt(bubble, position(0.5, 64.0, 0.0)).map { it.viewer } shouldBe listOf(alice)
            engine.instancesAt(bubble, position(25.0, 64.0, 0.0)) shouldBe emptyList()
        }

        test("countInside counts each player once across instances") {
            vips += alice.uniqueId
            vips += carol.uniqueId
            bob.teleport(Location(world, 1.0, 64.0, 0.0))
            engine.countInside(bubble, carol) shouldBe 1

            val overlapping = bubble.copy(shape = SphereShape(60.0))
            engine.countInside(overlapping, carol) shouldBe 3
        }

        test("a normal region answers with its single tracker") {
            val fixed = RegionDefinitionData(origin = ConstVar(position(0.0, 64.0, 0.0)), shape = SphereShape(2.0))
            engine.instances(fixed, bob) shouldBe listOf(engine.query(fixed, bob))
            engine.allInstances(fixed, bob) shouldBe listOf(engine.query(fixed, bob))
            engine.countInside(fixed, carol) shouldBe 2
        }
    }
}
