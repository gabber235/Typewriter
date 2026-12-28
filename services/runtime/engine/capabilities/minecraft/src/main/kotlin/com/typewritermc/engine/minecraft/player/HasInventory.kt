package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.events.OfProtagonist

/** What taking items from a player came to. */
sealed interface TakeResult {
    /** [count] items are gone. */
    data class Taken(
        val count: Int,
    ) : TakeResult

    /** Nothing was taken, for the reason in [message], which the player may read. */
    data class Refused(
        val message: String,
    ) : TakeResult
}

/**
 * A live player whose items can change. Each action does all it is asked or changes nothing, and refuses an item this
 * server cannot make exactly.
 *
 * What `matches` accepts is asked about each stack as it was at one moment. The stacks are compared again right before
 * they change, so an item that was swapped meanwhile is never taken unasked. A stack that cannot be fully read is never
 * asked about and never taken, and when it could have made up the amount, the refusal says that not every item could be
 * recognised instead of that there are too few.
 */
interface HasInventory : OfProtagonist {
    /** Gives the player all of [item], on stacks like it first and then in empty slots. */
    suspend fun give(item: Item): ActionResult

    /** Takes exactly [amount] of the items [matches] accepts, from as many stacks as that needs, in the order of the slots. */
    suspend fun take(
        amount: Int,
        matches: suspend (FoundItem) -> Boolean,
    ): TakeResult

    /** Takes exactly [amount] from the stack in [slot], or all of it when [amount] is null, when [matches] accepts it. */
    suspend fun takeFrom(
        slot: InventorySlot,
        amount: Int?,
        matches: suspend (FoundItem) -> Boolean,
    ): TakeResult

    /** Puts [item] in [slot], in place of what is there. */
    suspend fun put(
        item: Item,
        slot: InventorySlot,
    ): ActionResult

    /** Drops [item] in the world at [at], or where the player stands when it is null. */
    suspend fun drop(
        item: Item,
        at: Location?,
    ): ActionResult
}
