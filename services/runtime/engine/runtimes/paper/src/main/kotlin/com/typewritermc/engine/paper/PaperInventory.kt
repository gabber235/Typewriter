package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.player.ActionResult
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.minecraft.player.TakeResult
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.paper.item.InspectedStack
import com.typewritermc.engine.paper.item.MadeStack
import com.typewritermc.engine.paper.item.PLAYER_SLOTS
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.engine.paper.item.SeenStack
import com.typewritermc.engine.paper.item.SlotAmount
import com.typewritermc.engine.paper.item.numberOf
import com.typewritermc.engine.paper.item.placing
import com.typewritermc.engine.paper.item.taking
import kotlinx.coroutines.future.await
import org.bukkit.NamespacedKey
import org.bukkit.entity.Player
import org.bukkit.inventory.ItemStack
import org.bukkit.inventory.PlayerInventory
import org.bukkit.plugin.Plugin
import java.util.logging.Logger
import org.bukkit.Location as BukkitLocation

/**
 * Changes the items of [player] on the server's main thread, whichever thread asks. Every change is planned in full and
 * then made within one tick, so nothing comes between the two.
 */
internal class PaperInventory(
    private val player: Player,
    private val plugin: Plugin,
    private val items: PaperItems,
    private val stacks: PaperStacks,
) : HasInventory {
    override suspend fun give(item: Item): ActionResult =
        change(item) { stack ->
            val inventory = player.inventory
            val size = minOf(stack.maxStackSize, inventory.maxStackSize)
            val storage = inventory.storageContents.toList()
            val alike =
                storage.mapIndexedNotNull { slot, held ->
                    held?.takeIf { !it.isEmpty && it.isSimilar(stack) }?.let { SlotAmount(slot, it.amount) }
                }
            val empty = storage.indices.filter { storage[it]?.isEmpty ?: true }
            val places = placing(stack.amount, size, alike, empty) ?: return@change ActionResult.Refused("Your inventory is full.")
            val held = alike.associate { it.slot to it.amount }
            places.forEach { (slot, added) -> inventory.setItem(slot, stack.of((held[slot] ?: 0) + added)) }
            ActionResult.Done
        }

    override suspend fun take(
        amount: Int,
        matches: suspend (FoundItem) -> Boolean,
    ): TakeResult = take({ PLAYER_SLOTS.toList() }, amount, { _, _ -> "You do not have enough of the right item." }, matches)

    override suspend fun takeFrom(
        slot: InventorySlot,
        amount: Int?,
        matches: suspend (FoundItem) -> Boolean,
    ): TakeResult = take({ listOf(numberOf(slot)) }, amount, ::missingInSlot, matches)

    override suspend fun put(
        item: Item,
        slot: InventorySlot,
    ): ActionResult =
        change(item) { stack ->
            if (stack.amount > stack.maxStackSize) {
                return@change ActionResult.Refused("One slot holds at most ${stack.maxStackSize} of that item.")
            }
            player.inventory.run { setItem(numberOf(slot), stack) }
            ActionResult.Done
        }

    override suspend fun drop(
        item: Item,
        at: Location?,
    ): ActionResult {
        if (at != null) {
            val loading = plugin.onMainThread { at.here()?.let { it.world.getChunkAtAsync(it) } } ?: return ELSEWHERE
            // Paper completes it once the chunk is loaded, which an item needs to appear in.
            @Suppress("ForbiddenMethodCall/engineWaits")
            loading.await()
        }
        return change(item) { stack ->
            // Found again, since the world can unload and the player can walk on while the chunk loads.
            val place = if (at == null) player.location else at.here() ?: return@change ELSEWHERE
            val dropped = place.world.dropItem(place, stack)
            if (dropped.isInWorld) ActionResult.Done else ActionResult.Refused("Something stopped the item from dropping.")
        }
    }

    /** Makes a stack of [item] and does [block] with it, unless nothing can be done to the player or the stack cannot be made. */
    private suspend fun change(
        item: Item,
        block: (ItemStack) -> ActionResult,
    ): ActionResult =
        plugin.onMainThread {
            player.unable() ?: when (val made = items.stack(item)) {
                is MadeStack.Exact -> {
                    block(made.stack)
                }

                is MadeStack.Refused -> {
                    // The player cannot help it, so the reasons are for whoever runs the server.
                    logger.warning("This server cannot make an item for ${player.name}: ${made.problems.written()}")
                    ActionResult.Refused("This server cannot make that item.")
                }
            }
        }

    /**
     * Takes [amount] from the [slots] with a stack [matches] accepts, or all they hold when it is null. Too few are
     * refused with [missing], which gets how many items the slots hold and how many of them match. Asking a formula can
     * take longer than a tick, so it is asked between two looks, and only a look at which every item was asked about
     * before takes anything. An answer is for all the formula was told, since a reload can change that for an equal stack.
     * A lent item is not the player's, so it counts for nothing here.
     */
    private suspend fun take(
        slots: PlayerInventory.() -> List<Int>,
        amount: Int?,
        missing: (held: Int, matching: Int) -> String,
        matches: suspend (FoundItem) -> Boolean,
    ): TakeResult {
        if (amount != null && amount < 1) return TakeResult.Refused("At least one item has to be taken.")
        val accepted = HashMap<FoundItem, Boolean>()
        repeat(MAX_LOOKS) {
            when (val look = plugin.onMainThread { look(slots, amount, missing, accepted) }) {
                is Look.Decided -> return look.result
                is Look.Unasked -> look.items.forEach { accepted[it] = matches(it) }
            }
        }
        return TakeResult.Refused("Your items keep changing. Try again.")
    }

    private fun look(
        slots: PlayerInventory.() -> List<Int>,
        amount: Int?,
        missing: (held: Int, matching: Int) -> String,
        accepted: Map<FoundItem, Boolean>,
    ): Look {
        player.unable()?.let { return Look.Decided(TakeResult.Refused(it.message)) }
        val inventory = player.inventory
        val held = inventory.slots().mapNotNull { slot -> stacks.at(player, slot)?.takeUnless { it.stack.isLent }?.let { slot to it } }
        val unasked = held.mapNotNullTo(LinkedHashSet()) { (_, seen) -> seen.item?.takeIf { it !in accepted } }
        if (unasked.isNotEmpty()) return Look.Unasked(unasked)
        val matching =
            held
                .filter { (_, seen) -> seen.item?.let(accepted::get) == true }
                .map { (slot, seen) -> SlotAmount(slot, seen.stack.amount) }
        val taken = matching.taking(amount ?: matching.sumOf { it.amount }).orEmpty()
        if (taken.isEmpty()) {
            val found = matching.sumOf { it.amount }
            return Look.Decided(TakeResult.Refused(refusal(held.map { it.second }, found, amount, missing)))
        }
        val before = held.toMap()
        taken.forEach { (slot, count) ->
            val stack = before.getValue(slot).stack
            inventory.setItem(slot, if (count == stack.amount) null else stack.of(stack.amount - count))
        }
        return Look.Decided(TakeResult.Taken(taken.sumOf { it.amount }))
    }

    /** Why nothing is taken, now that only [matching] of the [held] items are known to match. */
    private fun refusal(
        held: List<SeenStack>,
        matching: Int,
        amount: Int?,
        missing: (held: Int, matching: Int) -> String,
    ): String {
        val unreadable = held.mapNotNull { seen -> (seen.inspected as? InspectedStack.Refused)?.let { seen.stack.amount to it.problems } }
        if (unreadable.isEmpty() || matching + unreadable.sumOf { it.first } < (amount ?: 1)) {
            return missing(held.sumOf { it.stack.amount }, matching)
        }
        val reasons = unreadable.flatMap { it.second }.distinct().written()
        logger.warning("Typewriter cannot fully read an item of ${player.name}, so it does not know whether to take it: $reasons")
        return "Not every item could be recognised, so nothing was taken."
    }

    /** This place on this server, or null when its world is not here. */
    private fun Location.here(): BukkitLocation? =
        NamespacedKey.fromString(world.key)?.let { plugin.server.getWorld(it) }?.let { BukkitLocation(it, x, y, z) }

    /** What one look at the inventory came to. */
    private sealed interface Look {
        class Decided(
            val result: TakeResult,
        ) : Look

        /** Nothing was taken, since the formula was not asked about these items yet. */
        class Unasked(
            val items: Set<FoundItem>,
        ) : Look
    }

    private companion object {
        /** An untouched inventory needs two looks. More are for items that move while the formula is asked. */
        const val MAX_LOOKS = 5
        val ELSEWHERE = ActionResult.Refused("That place is not on this server.")
        val logger: Logger = Logger.getLogger(PaperInventory::class.java.name)
    }
}

private fun missingInSlot(
    held: Int,
    matching: Int,
): String =
    when {
        held == 0 -> "There is nothing in that slot."
        matching == 0 -> "The item in that slot is not the right one."
        else -> "That slot holds only $matching of the right item."
    }

internal fun List<ItemMismatch>.written(): String = joinToString("; ") { (it.path + it.reason).joinToString(": ") }

private fun ItemStack.of(amount: Int): ItemStack = clone().also { it.amount = amount }
