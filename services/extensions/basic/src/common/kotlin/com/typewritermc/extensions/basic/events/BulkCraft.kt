package com.typewritermc.extensions.basic.events

/**
 * One click that crafts until it cannot any more, with [made] items per craft. Each craft uses one of every stack in the
 * grid, whose sizes are [ingredients]. [room] is how many more of the item the inventory holds, or null when the items
 * are thrown on the ground.
 */
data class BulkCraft(
    val made: Int,
    val ingredients: List<Int>,
    val room: Int?,
) {
    /** How many items come out. A craft that fits only in part still happens: the game drops what is left over. */
    val total: Int
        get() {
            val possible = ingredients.minOrNull() ?: 0
            val fitting = if (room == null) possible else Math.ceilDiv(room, made)
            return minOf(possible, fitting) * made
        }
}
