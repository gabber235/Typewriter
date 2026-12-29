package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.minecraft.key.Recipe
import com.typewritermc.engine.minecraft.player.Hand
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.found
import com.typewritermc.engine.paper.heldBy
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.engine.paper.typed
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.events.BulkCraft
import com.typewritermc.extensions.basic.events.ConsumeItem
import com.typewritermc.extensions.basic.events.CraftItem
import com.typewritermc.extensions.basic.events.DropItem
import com.typewritermc.extensions.basic.events.Fish
import com.typewritermc.extensions.basic.events.PickupItem
import org.bukkit.Keyed
import org.bukkit.entity.Item
import org.bukkit.entity.Player
import org.bukkit.event.entity.EntityPickupItemEvent
import org.bukkit.event.inventory.CraftItemEvent
import org.bukkit.event.inventory.InventoryAction
import org.bukkit.event.player.PlayerDropItemEvent
import org.bukkit.event.player.PlayerFishEvent
import org.bukkit.event.player.PlayerItemConsumeEvent
import org.bukkit.inventory.ItemStack

/** Reports everything a player finishes eating or drinking; a denied one keeps the item. */
class ConsumeItemSource(
    paper: PaperEvents,
    items: PaperItems,
) : Source<ConsumeItem, Unit> by paper.playerSource(
        PlayerItemConsumeEvent::class,
        ConsumeItem::class,
        causedBy = { player },
        convert = { ConsumeItem(player.protagonist, items.found(item), hand.typed ?: Hand.Main) },
    )

/**
 * Reports every click that crafts something. Paper also raises the event for a click on the result that takes nothing,
 * such as one with a full inventory or a full cursor.
 */
class CraftItemSource(
    paper: PaperEvents,
    items: PaperItems,
) : Source<CraftItem, Unit> by paper.source(
        CraftItemEvent::class,
        CraftItem::class,
        { whoClicked as? Player },
        causedBy = { whoClicked as? Player },
        convert = {
            // The recipe of an item such as a firework only has an example of what the grid gives.
            val result = inventory.result?.takeUnless(ItemStack::isEmpty)
            val amount = result?.let { crafted(it) } ?: 0
            if (result == null || amount == 0) {
                null
            } else {
                CraftItem(
                    protagonist = (whoClicked as Player).protagonist,
                    item = items.found(result),
                    amount = amount,
                    recipe = (recipe as? Keyed)?.let { Recipe(it.key.asString()) },
                )
            }
        },
    )

/** Reports every item a player drops; a denied one goes back to the player. */
class DropItemSource(
    paper: PaperEvents,
    items: PaperItems,
) : Source<DropItem, Unit> by paper.playerSource(
        PlayerDropItemEvent::class,
        DropItem::class,
        causedBy = { player },
        convert = { DropItem(player.protagonist, items.found(itemDrop.itemStack)) },
    )

/** Reports every item a player picks up. Meanwhile Paper has the stack on the ground hold only what the player has room for. */
class PickupItemSource(
    paper: PaperEvents,
    items: PaperItems,
) : Source<PickupItem, Unit> by paper.source(
        EntityPickupItemEvent::class,
        PickupItem::class,
        { entity as? Player },
        convert = { PickupItem((entity as Player).protagonist, items.found(item.itemStack), remaining) },
    )

/** Reports every item a player fishes up, and no other step of fishing. */
class FishSource(
    paper: PaperEvents,
    items: PaperItems,
    stacks: PaperStacks,
) : Source<Fish, Unit> by paper.playerSource(
        PlayerFishEvent::class,
        Fish::class,
        causedBy = { player },
        convert = {
            (caught as? Item)?.takeIf { state == PlayerFishEvent.State.CAUGHT_FISH }?.let {
                Fish(player.protagonist, items.found(it.itemStack), hand?.typed, stacks.heldBy(player))
            }
        },
    )

/** How many of [result] this click takes out of the grid. */
private fun CraftItemEvent.crafted(result: ItemStack): Int =
    when (action) {
        InventoryAction.MOVE_TO_OTHER_INVENTORY -> bulk(result, room = whoClicked.inventory.storageContents.sumOf { it.roomFor(result) })

        InventoryAction.DROP_ALL_SLOT -> bulk(result, room = null)

        InventoryAction.PICKUP_ALL, InventoryAction.PICKUP_SOME, InventoryAction.PICKUP_HALF, InventoryAction.PICKUP_ONE,
        InventoryAction.HOTBAR_SWAP, InventoryAction.DROP_ONE_SLOT,
        -> result.amount

        else -> 0
    }

private fun CraftItemEvent.bulk(
    result: ItemStack,
    room: Int?,
): Int = BulkCraft(result.amount, inventory.matrix.mapNotNull { it?.takeUnless(ItemStack::isEmpty)?.amount }, room).total

/** How many more of [result] fit in the slot that holds this. */
private fun ItemStack?.roomFor(result: ItemStack): Int =
    when {
        this == null || isEmpty -> result.maxStackSize
        isSimilar(result) -> (maxStackSize - amount).coerceAtLeast(0)
        else -> 0
    }
