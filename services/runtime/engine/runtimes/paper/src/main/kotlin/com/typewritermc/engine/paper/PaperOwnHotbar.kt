package com.typewritermc.engine.paper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.player.HasHotbar
import com.typewritermc.engine.paper.item.MadeStack
import com.typewritermc.engine.paper.item.PaperItems
import org.bukkit.NamespacedKey
import org.bukkit.entity.ArmorStand
import org.bukkit.entity.ItemFrame
import org.bukkit.entity.Player
import org.bukkit.event.EventPriority
import org.bukkit.event.entity.PlayerDeathEvent
import org.bukkit.event.inventory.ClickType
import org.bukkit.event.inventory.InventoryClickEvent
import org.bukkit.event.player.PlayerDropItemEvent
import org.bukkit.event.player.PlayerInteractAtEntityEvent
import org.bukkit.event.player.PlayerInteractEntityEvent
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.event.player.PlayerSwapHandItemsEvent
import org.bukkit.inventory.ItemStack
import org.bukkit.persistence.PersistentDataType
import org.bukkit.plugin.Plugin
import java.util.logging.Logger

/**
 * Lends [player] items in their hotbar, on the server's main thread, whichever thread asks.
 *
 * The player's own item is kept in the player's own data. The server saves that together with their inventory, so after a
 * crash an item is never there twice and never lost.
 */
internal class PaperOwnHotbar(
    private val player: Player,
    private val plugin: Plugin,
    private val items: PaperItems,
) : HasHotbar {
    override suspend fun lendHotbar(items: Map<Int, Item>) =
        plugin.onMainThread {
            for (slot in HOTBAR) {
                val stack = items[slot + 1]?.let(::made)
                if (stack == null) player.giveBackSlot(slot) else player.lendSlot(slot, stack)
            }
        }

    private fun made(item: Item): ItemStack? =
        when (val made = items.stack(item)) {
            is MadeStack.Exact -> {
                made.stack
            }

            is MadeStack.Refused -> {
                logger.warning("This server cannot make an item for the hotbar of ${player.name}: ${made.problems.written()}")
                null
            }
        }

    private companion object {
        val logger: Logger = Logger.getLogger(PaperOwnHotbar::class.java.name)
    }
}

/**
 * Keeps lent items where they are, whatever a player does with their inventory, and gives everyone their own back before the
 * server saves them, when they join after a crash and when they die.
 */
internal class PaperOwnHotbars(
    private val plugin: Plugin,
    private val events: PaperEvents,
) : RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        events.listen(InventoryClickEvent::class) { if (it.movesLent()) it.isCancelled = true }
        events.listen(PlayerDropItemEvent::class) { if (it.itemDrop.itemStack.isLent) it.isCancelled = true }
        events.listen(PlayerSwapHandItemsEvent::class) { if (it.mainHandItem.isLent || it.offHandItem.isLent) it.isCancelled = true }
        events.listen(PlayerInteractEntityEvent::class) { if (it.putsLentAway()) it.isCancelled = true }
        events.listen(PlayerInteractAtEntityEvent::class) { if (it.putsLentAway()) it.isCancelled = true }
        events.listen(PlayerDeathEvent::class, EventPriority.LOWEST) { it.dropOwn() }
        events.listen(PlayerJoinEvent::class, EventPriority.LOWEST) { it.player.giveBackHotbar() }
        events.listen(PlayerQuitEvent::class, EventPriority.MONITOR) { it.player.giveBackHotbar() }
        plugin.onMainThread { plugin.server.onlinePlayers.forEach { it.giveBackHotbar() } }
    }
}

/** The hotbar as Paper numbers it, which is one less than what a player sees. */
private val HOTBAR = 0..8

private val LENT = NamespacedKey("typewriter", "lent")

private fun ownSlot(slot: Int) = NamespacedKey("typewriter", "own_slot_$slot")

/** Whether this is an item Typewriter lent. The mark also keeps the game from stacking it with others. */
internal val ItemStack?.isLent: Boolean
    get() = this != null && !isEmpty && persistentDataContainer.has(LENT)

/** The bytes of the player's own item in [slot], none of them for an empty slot, or null when nothing was lent there. */
private fun Player.ownBytes(slot: Int): ByteArray? = persistentDataContainer.get(ownSlot(slot), PersistentDataType.BYTE_ARRAY)

private fun ByteArray.toStack(): ItemStack? = takeIf { it.isNotEmpty() }?.let(ItemStack::deserializeBytes)

/** The item the player gets back in [slot], or the one they have there when nothing was lent. */
internal fun Player.ownInSlot(slot: Int): ItemStack? {
    val own = ownBytes(slot) ?: return inventory.getItem(slot)?.takeUnless { it.isEmpty }
    return own.toStack()
}

internal fun Player.lendSlot(
    slot: Int,
    stack: ItemStack,
) {
    val there = inventory.getItem(slot)?.takeUnless { it.isEmpty || it.isLent }
    if (ownBytes(slot) == null) {
        persistentDataContainer.set(ownSlot(slot), PersistentDataType.BYTE_ARRAY, there?.serializeAsBytes() ?: ByteArray(0))
        inventory.setItem(slot, stack.lent())
    } else {
        inventory.setItem(slot, stack.lent())
        there?.let(::makeRoomFor)
    }
}

internal fun Player.giveBackSlot(slot: Int) {
    val own = ownBytes(slot) ?: return
    val there = inventory.getItem(slot)?.takeUnless { it.isEmpty || it.isLent }
    persistentDataContainer.remove(ownSlot(slot))
    val back = own.toStack()
    if (back == null && there != null) return
    inventory.setItem(slot, back)
    there?.let(::makeRoomFor)
}

private fun Player.giveBackHotbar() = HOTBAR.forEach(::giveBackSlot)

/** Something else gave the player [stack] in a slot that was lent, so it goes to another one, or on the ground when there is none. */
private fun Player.makeRoomFor(stack: ItemStack) = inventory.addItem(stack).values.forEach { world.dropItem(location, it) }

private fun ItemStack.lent(): ItemStack =
    clone().also {
        it.editPersistentDataContainer { data -> data.set(LENT, PersistentDataType.BOOLEAN, true) }
    }

private fun InventoryClickEvent.movesLent(): Boolean {
    val inventory = whoClicked.inventory
    val swapped =
        when (click) {
            ClickType.NUMBER_KEY -> inventory.getItem(hotbarButton)
            ClickType.SWAP_OFFHAND -> inventory.itemInOffHand
            else -> null
        }
    return currentItem.isLent || cursor.isLent || swapped.isLent
}

private fun PlayerInteractEntityEvent.putsLentAway(): Boolean =
    (rightClicked is ItemFrame || rightClicked is ArmorStand) && player.inventory.getItem(hand).isLent

/** The player drops their own items instead of the lent ones. What they are lent is put back once they are alive again. */
private fun PlayerDeathEvent.dropOwn() {
    if (keepInventory) return
    drops.removeIf { it.isLent }
    for (slot in HOTBAR) {
        val own = player.ownBytes(slot) ?: continue
        own.toStack()?.let(drops::add)
        player.persistentDataContainer.set(ownSlot(slot), PersistentDataType.BYTE_ARRAY, ByteArray(0))
    }
}
