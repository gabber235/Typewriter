package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.FilledSlot
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.item.Inventory
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.player.Hotbar
import com.typewritermc.engine.paper.isLent
import com.typewritermc.engine.paper.ownInSlot
import org.bukkit.entity.Player
import org.bukkit.inventory.ItemStack
import org.bukkit.inventory.PlayerInventory
import java.util.WeakHashMap

/** A copy of a [stack] nobody changes, and what looking at it gave. */
internal class SeenStack(
    val stack: ItemStack,
    val inspected: InspectedStack,
) {
    /** What it is, or null when that cannot be fully read. */
    val item: FoundItem? get() = (inspected as? InspectedStack.Exact)?.item
}

/**
 * What the stacks of online players are. Reading a stack is far slower than comparing one, and live values ask every
 * tick, so it keeps what each slot held last and reads a stack again only when it changed or after [forget]. Main thread only.
 */
class PaperStacks internal constructor(
    private val inspect: (ItemStack) -> InspectedStack,
) {
    constructor(items: PaperItems) : this(items::inspect)

    private val seen = WeakHashMap<Player, Array<SeenStack?>>()

    /** Reads every stack anew from here on, after a reload changed what the server gives the type of an equal stack. */
    internal fun forget() = seen.clear()

    /** The stack in [slot] of [player]'s inventory, or null when the slot is empty. */
    internal fun at(
        player: Player,
        slot: Int,
    ): SeenStack? {
        val slots = seen.getOrPut(player) { arrayOfNulls(PLAYER_SLOTS.count()) }
        val stack = player.inventory.getItem(slot)?.takeUnless { it.isEmpty }
        val last = slots[slot]
        if (last != null && last.stack == stack) return last
        val now = stack?.clone()?.let { SeenStack(it, inspect(it)) }
        slots[slot] = now
        return now
    }

    /** Everything [player] carries. */
    internal fun inventory(player: Player): Inventory {
        val held = PLAYER_SLOTS.mapNotNull { slot -> at(player, slot)?.let { slot.place to it.item } }
        return Inventory(
            filled = held.mapNotNull { (place, item) -> item?.let { FilledSlot(place, it) } },
            unreadable = held.filter { (_, item) -> item == null }.map { (place, _) -> place },
        )
    }

    /** What [player] has in their hotbar once nothing is lent to them, by the number a player gives a slot. */
    internal fun ownHotbar(player: Player): Hotbar =
        Hotbar(
            (0..8)
                .mapNotNull { slot ->
                    val lent = player.inventory.getItem(slot).isLent
                    val seen = if (lent) player.ownInSlot(slot)?.let { SeenStack(it, inspect(it)) } else at(player, slot)
                    seen?.item?.let { slot + 1 to it.stack }
                }.toMap(),
        )

    /** What [player] holds in both hands, or null when an item there cannot be fully read. */
    internal fun hands(player: Player): Hands? {
        val main = at(player, player.inventory.heldItemSlot)
        val off = at(player, OFF_HAND)
        if (listOfNotNull(main, off).any { it.item == null }) return null
        return Hands(main?.item, off?.item)
    }
}

/** Every slot of a player's inventory as Paper numbers them: the hotbar, the rows above it, the armor and the off hand. */
internal val PLAYER_SLOTS = 0..40

private const val BOOTS = 36
private const val LEGGINGS = 37
private const val CHESTPLATE = 38
private const val HELMET = 39
private const val OFF_HAND = 40

/** The place Paper numbers this. The main hand is one of the hotbar, so no number means it. */
private val Int.place: InventorySlot
    get() =
        when (this) {
            BOOTS -> InventorySlot.Boots
            LEGGINGS -> InventorySlot.Leggings
            CHESTPLATE -> InventorySlot.Chestplate
            HELMET -> InventorySlot.Helmet
            OFF_HAND -> InventorySlot.OffHand
            else -> InventorySlot.Storage(this)
        }

/** The number Paper has for [slot] now. */
internal fun PlayerInventory.numberOf(slot: InventorySlot): Int =
    when (slot) {
        is InventorySlot.Storage -> slot.index
        InventorySlot.MainHand -> heldItemSlot
        InventorySlot.OffHand -> OFF_HAND
        InventorySlot.Helmet -> HELMET
        InventorySlot.Chestplate -> CHESTPLATE
        InventorySlot.Leggings -> LEGGINGS
        InventorySlot.Boots -> BOOTS
    }
