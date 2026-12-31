package com.typewritermc.engine.paper

import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.events.EventKey
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.paper.BlockBreakSource
import com.typewritermc.extensions.basic.paper.DropItemSource
import com.typewritermc.extensions.basic.paper.InteractBlockSource
import com.typewritermc.extensions.basic.paper.InteractSource
import com.typewritermc.extensions.basic.paper.PlayerChatSource
import com.typewritermc.extensions.basic.paper.PlayerJoinSource
import com.typewritermc.extensions.basic.paper.PlayerRespawnSource
import com.typewritermc.extensions.basic.paper.TeleportSource
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.papermc.paper.chat.ChatRenderer
import io.papermc.paper.event.player.AsyncChatEvent
import net.kyori.adventure.chat.SignedMessage
import net.kyori.adventure.text.Component
import org.bukkit.Location
import org.bukkit.NamespacedKey
import org.bukkit.Server
import org.bukkit.World
import org.bukkit.block.Block
import org.bukkit.block.BlockFace
import org.bukkit.block.data.BlockData
import org.bukkit.entity.Item
import org.bukkit.entity.Player
import org.bukkit.event.Event
import org.bukkit.event.Listener
import org.bukkit.event.block.Action
import org.bukkit.event.block.BlockBreakEvent
import org.bukkit.event.player.PlayerDropItemEvent
import org.bukkit.event.player.PlayerInteractEvent
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerRespawnEvent
import org.bukkit.event.player.PlayerTeleportEvent
import org.bukkit.inventory.EquipmentSlot
import org.bukkit.inventory.ItemStack
import org.bukkit.inventory.PlayerInventory
import org.bukkit.plugin.EventExecutor
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.PluginManager
import java.util.UUID
import com.typewritermc.events.Event as TypewriterEvent

/** What Paper raises when a player [does], the source of the basic extension that reports it, and [whose] doing it is. */
private class Raised(
    val does: String,
    val whose: Origin?,
    val event: Event,
    val source: (PaperEvents) -> Source<*, Unit>,
)

/** Who the sources of the basic extension say caused an event. */
val PaperEventsTest by testSuite {
    test("a player causes what they do, such as a click, and not what happens to them, such as a step on a pressure plate") {
        val items = PaperItems(silentServer(), emptyList())
        val stacks = PaperStacks(items)
        val table =
            listOf(
                Raised("breaks a block", alex.eventOrigin, BlockBreakEvent(plate, alex)) { BlockBreakSource(it, stacks) },
                Raised("drops an item", alex.eventOrigin, PlayerDropItemEvent(alex, dropped)) { DropItemSource(it, items) },
                Raised("chats", alex.eventOrigin, chat()) { PlayerChatSource(it) },
                Raised("clicks a block", alex.eventOrigin, click(Action.RIGHT_CLICK_BLOCK)) { InteractBlockSource(it, stacks) },
                Raised("clicks", alex.eventOrigin, click(Action.RIGHT_CLICK_BLOCK)) { InteractSource(it, stacks) },
                Raised("steps on that block", null, click(Action.PHYSICAL)) { InteractBlockSource(it, stacks) },
                Raised("steps", null, click(Action.PHYSICAL)) { InteractSource(it, stacks) },
                Raised("joins", null, PlayerJoinEvent(alex, Component.empty())) { PlayerJoinSource(it) },
                Raised("is teleported", null, PlayerTeleportEvent(alex, here, here)) { TeleportSource(it) },
                Raised("respawns", null, respawn()) { PlayerRespawnSource(it) },
            )

        table.associate { it.does to it.origin() } shouldBe table.associate { it.does to it.whose }
    }
}

private val overworld: World = standIn("overworld") { _, _ -> NamespacedKey.minecraft("overworld") }
private val here = Location(overworld, 0.0, 64.0, 0.0)

private val nothing: ItemStack =
    object : ItemStack() {
        override fun isEmpty() = true
    }
private val dropped: Item = standIn("dropped item") { _, _ -> nothing }

private val alex: Player =
    standIn("alex") { method, _ ->
        when (method) {
            "getUniqueId" -> UUID.fromString("ec561538-f3fd-461d-aff5-086b22154bce")
            "getLocation" -> here
            "isSneaking" -> false
            "getInventory" -> emptyInventory
            else -> error("Alex answers no $method")
        }
    }

private val emptyInventory: PlayerInventory =
    standIn("empty inventory") { method, _ ->
        when (method) {
            "getItemInMainHand" -> nothing
            "getHeldItemSlot" -> 0
            "getItem" -> null
            else -> error("The inventory answers no $method")
        }
    }

private val plate: Block =
    standIn("pressure plate") { method, _ ->
        when (method) {
            "getWorld" -> overworld
            "getX", "getY", "getZ" -> 0
            "getBlockData" -> standIn<BlockData>("state of the plate") { _, _ -> "minecraft:stone_pressure_plate[powered=false]" }
            else -> error("The plate answers no $method")
        }
    }

private fun click(action: Action): PlayerInteractEvent {
    val hand = EquipmentSlot.HAND.takeUnless { action == Action.PHYSICAL }
    return PlayerInteractEvent(alex, action, null, plate, BlockFace.UP, hand)
}

private fun chat(): AsyncChatEvent {
    val signed = standIn<SignedMessage>("signed message") { method, _ -> error("The signed message answers no $method") }
    val hello = Component.text("Hello")
    return AsyncChatEvent(true, alex, emptySet(), ChatRenderer.defaultRenderer(), hello, hello, signed)
}

private fun respawn() = PlayerRespawnEvent(alex, here, false, false, false, PlayerRespawnEvent.RespawnReason.DEATH)

/** Who the source tells caused the event, once Paper raises it. */
private fun Raised.origin(): Origin? {
    val listeners = mutableListOf<(Event) -> Unit>()
    val origins = mutableListOf<Origin?>()
    PaperEvents(pluginOf(listeners)).use { paper ->
        serve(source(paper), origins)
        listeners.forEach { it(event) }
    }
    return origins.single()
}

/** Serves alex with [source], which notes in [origins] who caused each event. */
private fun <E : TypewriterEvent> serve(
    source: Source<E, Unit>,
    origins: MutableList<Origin?>,
) {
    val sink =
        object : Sink<E> {
            override fun decide(
                event: E,
                origin: Origin?,
                apply: (Outcome<E>) -> Unit,
            ) {
                origins += origin
            }
        }
    source.open(sink).changed(mapOf(EventKey(alex.protagonist, Unit) to Unit), emptySet())
}

/** A plugin whose server raises each event to all of [listeners]. */
private fun pluginOf(listeners: MutableList<(Event) -> Unit>): Plugin {
    val manager =
        standIn<PluginManager>("plugin manager") { method, arguments ->
            check(method == "registerEvent") { "The plugin manager answers no $method" }
            val (listener, executor) = arguments[1] as Listener to arguments[3] as EventExecutor
            listeners.add { executor.execute(listener, it) }
        }
    val server = standIn<Server>("server") { _, _ -> manager }
    return standIn("plugin") { _, _ -> server }
}
