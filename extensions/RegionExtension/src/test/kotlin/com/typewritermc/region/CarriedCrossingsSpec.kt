package com.typewritermc.region

import com.typewritermc.core.entries.Library
import com.typewritermc.core.entries.Ref
import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.World
import com.typewritermc.engine.paper.TypewriterPaperPlugin
import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.engine.paper.entry.entries.ComputeVar
import com.typewritermc.engine.paper.entry.entries.ConstVar
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.data.RegionDefinitionData
import com.typewritermc.region.handler.EnterExitHandler
import com.typewritermc.region.shape.SphereShape
import com.typewritermc.region.tracker.PlayerBody
import com.typewritermc.region.tracker.RegionTracker
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.mockk.mockk
import net.kyori.adventure.text.Component
import org.bukkit.Location
import org.bukkit.entity.Player
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerMoveEvent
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

class CarriedCrossingsSpec : FunSpec() {
    private lateinit var server: ServerMock
    private lateinit var world: WorldMock
    private lateinit var alice: PlayerMock
    private lateinit var bob: PlayerMock
    private lateinit var carol: PlayerMock
    private lateinit var engine: RegionEngine

    private val vips = mutableSetOf<UUID>()
    private val vipsRef = Ref("vips", AudienceEntry::class)
    private val events = mutableListOf<String>()
    private var audienceReady = true

    private val bubble = RegionDefinitionData(
        origin = ComputeVar { viewer, _ -> viewer.location.toPosition() },
        shape = SphereShape(2.0),
        carriers = vipsRef,
    )

    private fun position(x: Double, y: Double, z: Double) =
        Position(World(world.uid.toString()), x, y, z, 0f, 0f)

    private fun location(x: Double, y: Double, z: Double) = Location(world, x, y, z)

    private fun move(engine: RegionEngine, player: Player, to: Location): PlayerMoveEvent {
        val from = player.location
        player.teleport(to)
        val event = PlayerMoveEvent(player, from, to)
        engine.onMove(event)
        return event
    }

    private fun subscribe() = engine.observeInstances(bubble, null) { tracker ->
        EnterExitHandler(
            owner = "test",
            onEnter = { p, cause, _ -> events += "enter ${p.name} in ${tracker.viewer!!.name} $cause"; false },
            onLeave = { p, cause, _ -> events += "leave ${p.name} in ${tracker.viewer!!.name} $cause"; false },
        )
    }!!

    /**
     * Runs out the ticks in which new instances are silent. Only a poll that finds a known
     * definition counts as one, so the definition has to be named before this.
     */
    private fun closeSilentWindow() {
        repeat(RegionEngine.SILENT_AFTER_PUBLISH_TICKS) { engine.pollCarriers() }
    }

    init {
        beforeSpec {
            server = MockBukkit.mock()
            world = server.addSimpleWorld("crossings-world")
            startKoin {
                modules(
                    module {
                        single { mockk<PlayerSessionManager>(relaxed = true) }
                        single<JavaPlugin> { mockk<TypewriterPaperPlugin>(relaxed = true) }
                        single { Library() }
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
            events.clear()
            alice.teleport(location(0.0, 64.0, 0.0))
            bob.teleport(location(1.0, 64.0, 0.0))
            carol.teleport(location(50.0, 64.0, 0.0))
            engine = RegionEngine()
            engine.isCarrier = { _, player -> player.uniqueId in vips }
            audienceReady = true
            engine.carrierAudienceReady = { audienceReady }
            engine.recordRoster(server.onlinePlayers)
        }

        test("a bystander walking into a carrier's region enters it") {
            bob.teleport(location(10.0, 64.0, 0.0))
            vips += alice.uniqueId; subscribe()
            move(engine, bob, location(1.0, 64.0, 0.0))
            events shouldBe listOf("enter ${bob.name} in ${alice.name} PLAYER_MOVED")
        }

        test("a carrier walking into a bystander engulfs them") {
            alice.teleport(location(10.0, 64.0, 0.0)); vips += alice.uniqueId; subscribe()
            alice.teleport(location(0.0, 64.0, 0.0))
            engine.allInstances(bubble, bob).forEach(engine::refreshAndReconcile)
            events shouldBe listOf("enter ${bob.name} in ${alice.name} ENGULFED")
        }

        test("becoming a carrier engulfs the players already inside") {
            subscribe(); closeSilentWindow()
            vips += alice.uniqueId; engine.pollCarriers()
            events shouldBe listOf("enter ${bob.name} in ${alice.name} ENGULFED")
        }

        test("an instance built once the carrier audience is ready after a publish fires nothing") {
            audienceReady = false
            vips += alice.uniqueId; val subscription = subscribe()
            subscription.trackers shouldBe emptyList()

            audienceReady = true
            engine.pollCarriers()
            subscription.trackers.map { it.viewer } shouldBe listOf(alice)
            events shouldBe emptyList()
            move(engine, bob, location(10.0, 64.0, 0.0))
            move(engine, bob, location(1.0, 64.0, 0.0))
            events shouldBe listOf(
                "leave ${bob.name} in ${alice.name} PLAYER_MOVED",
                "enter ${bob.name} in ${alice.name} PLAYER_MOVED",
            )
        }

        test("polls while no carrier audience is ready do not use up the silent ticks") {
            audienceReady = false
            vips += alice.uniqueId; val subscription = subscribe()
            repeat(RegionEngine.SILENT_AFTER_PUBLISH_TICKS + 1) { engine.pollCarriers() }

            audienceReady = true
            engine.pollCarriers()
            subscription.trackers.map { it.viewer } shouldBe listOf(alice)
            events shouldBe emptyList()
        }

        test("the last silent tick is still silent and the one after it is not") {
            subscribe()
            repeat(RegionEngine.SILENT_AFTER_PUBLISH_TICKS - 1) { engine.pollCarriers() }

            vips += alice.uniqueId; engine.pollCarriers()
            events shouldBe emptyList()

            vips -= alice.uniqueId; engine.pollCarriers()
            vips += alice.uniqueId; engine.pollCarriers()
            events shouldBe listOf(
                "leave ${bob.name} in ${alice.name} ENGULFED",
                "enter ${bob.name} in ${alice.name} ENGULFED",
            )
        }

        test("a carrier joining during the silent ticks fires nothing") {
            val subscription = subscribe()
            vips += alice.uniqueId; engine.onJoined(PlayerJoinEvent(alice, Component.empty()))
            subscription.trackers.map { it.viewer } shouldBe listOf(alice)
            events shouldBe emptyList()
        }

        test("a carrier joining after the silent ticks engulfs the players already inside") {
            subscribe(); closeSilentWindow()
            vips += alice.uniqueId; engine.onJoined(PlayerJoinEvent(alice, Component.empty()))
            events shouldBe listOf("enter ${bob.name} in ${alice.name} ENGULFED")
        }

        test("a slow definition gets its instances during the silent ticks, off its refresh rate") {
            val slow = bubble.copy(refreshRateTicks = RegionEngine.SILENT_AFTER_PUBLISH_TICKS * 2)
            audienceReady = false
            vips += alice.uniqueId
            val subscription = engine.observeInstances(slow, null) { EnterExitHandler(owner = "test") }!!

            audienceReady = true
            engine.pollCarriers(dueAt = 1)
            subscription.trackers.map { it.viewer } shouldBe listOf(alice)

            closeSilentWindow()
            vips += carol.uniqueId; engine.pollCarriers(dueAt = 1)
            subscription.trackers.map { it.viewer } shouldBe listOf(alice)
        }

        test("losing the carrier makes its members leave") {
            vips += alice.uniqueId; subscribe(); events.clear()
            vips -= alice.uniqueId; engine.pollCarriers()
            events shouldBe listOf("leave ${bob.name} in ${alice.name} ENGULFED")
        }

        test("a quitting carrier's members leave before the instance is gone") {
            vips += alice.uniqueId; subscribe(); events.clear()
            engine.onQuit(PlayerQuitEvent(alice, Component.empty(), PlayerQuitEvent.QuitReason.DISCONNECTED))
            events shouldBe listOf("leave ${bob.name} in ${alice.name} ENGULFED")
        }

        test("two carriers standing together enter each other's region only") {
            subscribe(); closeSilentWindow()
            vips += alice.uniqueId; vips += bob.uniqueId; engine.pollCarriers()
            events.toSet() shouldBe setOf(
                "enter ${bob.name} in ${alice.name} ENGULFED",
                "enter ${alice.name} in ${bob.name} ENGULFED",
            )
        }

        test("a carrier in another world does not reach a bystander at the same coordinates") {
            val nether = server.addSimpleWorld("other")
            alice.teleport(Location(nether, 0.0, 64.0, 0.0)); vips += alice.uniqueId; subscribe()
            move(engine, bob, location(0.5, 64.0, 0.0))
            events shouldBe emptyList()
        }

        test("a carrier changing world leaves the bystander behind") {
            vips += alice.uniqueId; subscribe(); events.clear()
            alice.teleport(Location(server.addSimpleWorld("away"), 0.0, 64.0, 0.0))
            engine.allInstances(bubble, bob).forEach(engine::refreshAndReconcile)
            events shouldBe listOf("leave ${bob.name} in ${alice.name} ENGULFED")
        }

        test("a bystander who moved since the snapshot is still reconciled against a moving instance") {
            alice.teleport(location(10.0, 64.0, 0.0)); bob.teleport(location(7.0, 64.0, 0.0))
            vips += alice.uniqueId; subscribe()
            val bodies = server.onlinePlayers.associate { it.uniqueId to PlayerBody.of(it) }
            val reconcile = engine.measureReconcile(engine.allInstances(bubble, bob).single(), bodies)
            bob.teleport(location(1.2, 64.0, 0.0)); alice.teleport(location(0.0, 64.0, 0.0))
            engine.allInstances(bubble, bob).single().refresh()
            engine.applyReconciles(listOfNotNull(reconcile))
            events shouldBe listOf("enter ${bob.name} in ${alice.name} ENGULFED")
        }

        test("cancelling the subscription fires nothing") {
            vips += alice.uniqueId; val subscription = subscribe(); events.clear()
            subscription.cancel()
            events shouldBe emptyList()
        }

        test("a normal region gets one handler on its single tracker") {
            val fixed = RegionDefinitionData(origin = ConstVar(position(0.0, 64.0, 0.0)), shape = SphereShape(2.0))
            val built = mutableListOf<RegionTracker>()
            val subscription = engine.observeInstances(fixed, null) { tracker ->
                built += tracker
                EnterExitHandler(owner = "test", onEnter = { p, _, _ -> events += "enter ${p.name}"; false })
            }!!
            subscription.trackers shouldBe listOf(engine.registeredTracker(fixed, bob))
            built shouldBe subscription.trackers

            move(engine, carol, location(0.5, 64.0, 0.0))
            events shouldBe listOf("enter ${carol.name}")

            subscription.cancel()
            subscription.trackers shouldBe emptyList()
            engine.registeredTracker(fixed, bob) shouldBe null
        }

        test("a viewer placed region without a viewer gets no subscription") {
            val following = bubble.copy(carriers = Ref("", AudienceEntry::class))
            engine.observeInstances(following, null) { EnterExitHandler(owner = "test") } shouldBe null
        }

        test("every instance gets its own handler, also the ones created later") {
            vips += alice.uniqueId
            val built = mutableListOf<Player?>()
            val subscription = engine.observeInstances(bubble, null) { tracker ->
                built += tracker.viewer
                EnterExitHandler(owner = "test")
            }!!
            built shouldBe listOf(alice)

            vips += carol.uniqueId; engine.pollCarriers()
            built shouldBe listOf(alice, carol)
            subscription.trackers.map { it.viewer }.toSet() shouldBe setOf(alice, carol)
            subscription.trackers.forEach { it.debugSnapshot().enterExitHandlers shouldBe 1 }

            val instances = subscription.trackers
            subscription.cancel()
            subscription.trackers shouldBe emptyList()
            instances.forEach { it.debugSnapshot().enterExitHandlers shouldBe 0 }

            vips += bob.uniqueId; engine.pollCarriers()
            built shouldBe listOf(alice, carol)
        }

        test("a subscription forgets the handler of an instance that went away") {
            vips += alice.uniqueId
            val subscription = subscribe()
            val instance = subscription.trackers.single()
            vips -= alice.uniqueId; engine.pollCarriers()
            subscription.trackers shouldBe emptyList()
            instance.debugSnapshot().enterExitHandlers shouldBe 0
        }

        test("a subscription outlives the carried sets being dropped") {
            vips += alice.uniqueId
            val subscription = subscribe()
            val before = subscription.trackers.single()
            engine.dropCarriedSets()
            subscription.trackers shouldBe emptyList()
            before.debugSnapshot().enterExitHandlers shouldBe 0

            val after = engine.allInstances(bubble, bob).single()
            subscription.trackers shouldBe listOf(after)
            events shouldBe emptyList()
            move(engine, bob, location(10.0, 64.0, 0.0))
            events shouldBe listOf("leave ${bob.name} in ${alice.name} PLAYER_MOVED")
        }

        test("a subscription made before a publish gets its handlers on the instances built after it") {
            vips += alice.uniqueId
            val subscription = subscribe()
            audienceReady = false
            engine.resetCarriedSets()
            subscription.trackers shouldBe emptyList()

            audienceReady = true

            engine.pollCarriers()
            subscription.trackers.map { it.viewer } shouldBe listOf(alice)
            events shouldBe emptyList()
            move(engine, bob, location(10.0, 64.0, 0.0))
            events shouldBe listOf("leave ${bob.name} in ${alice.name} PLAYER_MOVED")
        }

        test("a carrier never crosses their own instance") {
            vips += alice.uniqueId; subscribe()
            move(engine, alice, location(0.5, 64.0, 0.0))
            engine.allInstances(bubble, bob).forEach(engine::refreshAndReconcile)
            vips -= alice.uniqueId; engine.pollCarriers()
            events shouldBe listOf("leave ${bob.name} in ${alice.name} ENGULFED")
        }
    }
}
