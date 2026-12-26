package com.typewritermc.engine.minecraft.item

import com.typewritermc.types.TypewriterRecordContract

/**
 * An item an entry gives, shows or compares. [MinecraftItem] is the game's own form. A plugin adds its form by
 * implementing this with its own record, such as an id and a level, and creators then choose between them.
 */
@TypewriterRecordContract
interface Item {
    /** How many items the stack holds. */
    val amount: Int

    /** This item in another [amount]. An implementation returns its own type. */
    fun withAmount(amount: Int): Item

    /** Everything about this item that a server on [version] could not keep; empty when it fits. */
    fun mismatches(version: GameVersion): List<ItemMismatch> = emptyList()
}

/**
 * One thing a server cannot keep of an item. [path] leads to it through component keys and the places of held items,
 * such as `minecraft:container`, `4`, `minecraft:weapon`.
 */
data class ItemMismatch(
    val path: List<String>,
    val reason: String,
)
