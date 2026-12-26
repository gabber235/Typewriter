package com.typewritermc.engine.paper.item

/** An [amount] of items in, from or for the inventory slot [slot]. */
internal data class SlotAmount(
    val slot: Int,
    val amount: Int,
)

/** What to take from each of these slots, in their order, to have exactly [amount], or null when they hold too few. */
internal fun List<SlotAmount>.taking(amount: Int): List<SlotAmount>? {
    var left = amount
    val taken =
        buildList {
            for (slot in this@taking) {
                if (left == 0) break
                val share = minOf(left, slot.amount)
                add(slot.copy(amount = share))
                left -= share
            }
        }
    return taken.takeIf { left == 0 }
}

/**
 * What to add to each slot to place all of [amount] items: first to the stacks [alike], up to [stackSize], then to the
 * [empty] slots. Null when not all of it fits.
 */
internal fun placing(
    amount: Int,
    stackSize: Int,
    alike: List<SlotAmount>,
    empty: List<Int>,
): List<SlotAmount>? {
    val room = alike.map { SlotAmount(it.slot, stackSize - it.amount) } + empty.map { SlotAmount(it, stackSize) }
    return room.filter { it.amount > 0 }.taking(amount)
}
