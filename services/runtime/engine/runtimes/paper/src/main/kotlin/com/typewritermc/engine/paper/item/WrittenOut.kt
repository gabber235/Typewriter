package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.MAX_ITEM_NESTING
import com.typewritermc.engine.minecraft.item.MAX_NBT_SIZE
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.on
import com.typewritermc.engine.minecraft.key.ItemType

/**
 * This item with exactly the components it has on a server that gives each type its [defaults], so it has no others
 * anywhere. The same goes for every item inside it, at any depth, those a type holds by default included. An item of a
 * plugin inside it stays as it is, since only that plugin says what it has.
 *
 * Refuses with every default Typewriter cannot read and where it is, as leaving one out would take it off the item.
 */
internal fun MinecraftItem.writtenOut(defaults: (ItemType) -> ItemDefaults): MinecraftItem = WritingOut(defaults).all(this)

private class WritingOut(
    private val defaults: (ItemType) -> ItemDefaults,
) {
    private val problems = mutableListOf<ItemMismatch>()

    /** How many more items and components may be written. Types that hold each other by default would never end. */
    private var room = MAX_WRITTEN_OUT

    fun all(item: MinecraftItem): MinecraftItem {
        val written = write(item, path = emptyList(), depth = 1)
        if (room < 0) refuse("Written out with its defaults, this item holds more than $MAX_WRITTEN_OUT parts.")
        if (problems.isNotEmpty()) throw Unfaithful(problems.toList())
        return written
    }

    /** What [item] at [path] is written out, or [item] itself once the whole is refused anyway. */
    private fun write(
        item: MinecraftItem,
        path: List<String>,
        depth: Int,
    ): MinecraftItem {
        room--
        if (room < 0) return item
        if (depth > MAX_ITEM_NESTING) {
            problems += ItemMismatch(path, "Items can hold items at most $MAX_ITEM_NESTING deep.")
            return item
        }
        val all = item.components.on(defaults(item.type))
        room -= all.components.size + all.unread.size
        val unread = all.unread.map { it.key }.sorted()
        problems += unread.map { ItemMismatch(path + it, "Typewriter cannot read this default of the item.") }
        val components = all.components.mapTo(LinkedHashSet<ItemComponent>()) { it.writtenOut(path, depth) }
        return if (room < 0 || problems.isNotEmpty()) item else item.copy(components = ItemComponents.Exact(components))
    }

    private fun ItemComponent.writtenOut(
        path: List<String>,
        depth: Int,
    ): ItemComponent =
        mapHeld { place, held ->
            if (held is MinecraftItem) write(held, path + address().type.key + place, depth + 1) else held
        }
}

/** The most items and components a written out item may have together, as many as the custom data of one item has values. */
internal const val MAX_WRITTEN_OUT = MAX_NBT_SIZE
