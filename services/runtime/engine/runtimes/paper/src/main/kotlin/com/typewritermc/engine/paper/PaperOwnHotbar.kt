@file:Suppress("UnstableApiUsage")

package com.typewritermc.engine.paper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.player.HasHotbar
import com.typewritermc.engine.paper.item.MadeStack
import com.typewritermc.engine.paper.item.PLAYER_SLOTS
import com.typewritermc.engine.paper.item.PaperItems
import io.papermc.paper.block.TileStateInventoryHolder
import io.papermc.paper.datacomponent.DataComponentTypes
import org.bukkit.Material
import org.bukkit.NamespacedKey
import org.bukkit.Tag
import org.bukkit.block.BlockState
import org.bukkit.block.Campfire
import org.bukkit.block.Container
import org.bukkit.block.data.Powerable
import org.bukkit.entity.Allay
import org.bukkit.entity.ArmorStand
import org.bukkit.entity.ItemFrame
import org.bukkit.entity.Player
import org.bukkit.event.Event
import org.bukkit.event.EventPriority
import org.bukkit.event.block.Action
import org.bukkit.event.entity.EntityPickupItemEvent
import org.bukkit.event.entity.PlayerDeathEvent
import org.bukkit.event.inventory.ClickType
import org.bukkit.event.inventory.InventoryClickEvent
import org.bukkit.event.player.PlayerDropItemEvent
import org.bukkit.event.player.PlayerInteractAtEntityEvent
import org.bukkit.event.player.PlayerInteractEntityEvent
import org.bukkit.event.player.PlayerInteractEvent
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
            player.removeStrays()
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
    private val deaths = OwnDrops()

    context(scope: RuntimeScope)
    override suspend fun register() {
        events.listen(InventoryClickEvent::class) { if (it.movesLent()) it.isCancelled = true }
        events.listen(PlayerDropItemEvent::class) { if (it.itemDrop.itemStack.isLent) it.isCancelled = true }
        events.listen(PlayerSwapHandItemsEvent::class) { if (it.mainHandItem.isLent || it.offHandItem.isLent) it.isCancelled = true }
        events.listen(PlayerInteractEntityEvent::class) { if (it.putsLentAway()) it.isCancelled = true }
        events.listen(PlayerInteractAtEntityEvent::class) { if (it.putsLentAway()) it.isCancelled = true }
        events.listen(PlayerInteractEvent::class) { if (it.putsLentInBlock()) it.setUseInteractedBlock(Event.Result.DENY) }
        // Paper calls every click in the air cancelled. Last, so what a creator made of the click still happens.
        events.listen(PlayerInteractEvent::class, EventPriority.HIGHEST, ignoreCancelled = false) {
            if (it.putsLentOn()) it.setUseItemInHand(Event.Result.DENY)
        }
        events.listen(EntityPickupItemEvent::class, EventPriority.LOWEST) { it.removeLent() }
        events.listen(PlayerDeathEvent::class, EventPriority.LOWEST) { deaths.offer(it) }
        events.listen(PlayerDeathEvent::class, EventPriority.MONITOR, ignoreCancelled = false) { deaths.settle(it) }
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

/** Whether the player has a lent item in [slot], or had one there that is used up by now. */
internal fun Player.isLending(slot: Int): Boolean = slot in HOTBAR && persistentDataContainer.has(ownSlot(slot))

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

private fun Player.giveBackHotbar() {
    HOTBAR.forEach(::giveBackSlot)
    removeStrays()
}

/** Takes away each lent item that left its slot in a way nothing here stops, such as an arrow that was shot. */
private fun Player.removeStrays() {
    for (slot in PLAYER_SLOTS) if (!isLending(slot) && inventory.getItem(slot).isLent) inventory.setItem(slot, null)
}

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
    (rightClicked is ItemFrame || rightClicked is ArmorStand || rightClicked is Allay) && player.inventory.getItem(hand).isLent

private fun PlayerInteractEvent.putsLentInBlock(): Boolean {
    if (action != Action.RIGHT_CLICK_BLOCK) return false
    val block = clickedBlock?.state ?: return false
    return if (block.takesHotbar) HOTBAR.any { player.inventory.getItem(it).isLent } else item.isLent && block.takesFromHand
}

/** Whether this click puts the item in the hand on, as with a helmet, and takes what the player wears in its place. */
private fun PlayerInteractEvent.putsLentOn(): Boolean =
    action.isRightClick && item.isLent && item?.getData(DataComponentTypes.EQUIPPABLE)?.swappable() == true

/** The shelves, or null when the game this Paper runs is older than them. */
private val SHELVES: Tag<Material>? by lazy { ifReleased { Tag.WOODEN_SHELVES } }

/** Whether a click swaps slots of the hotbar with what is on this block, whatever is in the hand. */
private val BlockState.takesHotbar: Boolean
    get() = SHELVES?.isTagged(type) == true && (blockData as? Powerable)?.isPowered == true

/** Whether a click puts the item in the hand into this block, such as a decorated pot. A chest opens instead. */
private val BlockState.takesFromHand: Boolean
    get() = this is Campfire || (this is TileStateInventoryHolder && this !is Container)

/** A lent item that lies in the world belongs to nobody. */
private fun EntityPickupItemEvent.removeLent() {
    if (!item.itemStack.isLent) return
    isCancelled = true
    item.remove()
}

/**
 * Has a player who dies drop their own items instead of the lent ones. What they are lent is put back once they are alive
 * again. Another plugin can still cancel the death or keep the inventory, so their own items stay kept until all of them
 * were asked. An item one of them chose to keep is put in the inventory by the game itself. [read] makes an item of what was kept.
 */
internal class OwnDrops(
    private val read: (ByteArray) -> ItemStack? = ByteArray::toStack,
) {
    /** The deaths that drop the player's own items. */
    private val offered = mutableSetOf<PlayerDeathEvent>()

    fun offer(death: PlayerDeathEvent) {
        if (death.keepInventory) return
        offered += death
        death.drops.removeIf { it.isLent }
        HOTBAR.mapNotNullTo(death.drops) { slot -> death.player.ownBytes(slot)?.let(read) }
    }

    fun settle(death: PlayerDeathEvent) {
        if (!offered.remove(death) || death.isCancelled || death.keepInventory) return
        for (slot in HOTBAR) {
            if (death.player.ownBytes(slot) == null) continue
            death.player.persistentDataContainer.set(ownSlot(slot), PersistentDataType.BYTE_ARRAY, ByteArray(0))
        }
    }
}
