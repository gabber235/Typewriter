package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.text.look

/**
 * What items come to on a server whose types have these [defaults]: equal for two items that are the same there, whether
 * they write out the defaults of their type or inherit them. An item of a type without known defaults is only the same as
 * one that says it in the same way.
 */
internal class ItemForms(
    private val defaults: Map<ItemType, ItemDefaults>,
) {
    /** What [item] is apart from its type and amount: the least it changes of its type. */
    fun of(item: MinecraftItem): Any {
        val own = defaults[item.type] ?: return item.components
        val standard = own.components.associateBy { it.address().type }
        val types = standard.keys + own.unread
        val changes = item.components.over(types)
        // A type can hold itself by default, so its defaults are read without them. That way this always ends.
        val inDefaults = ItemForms(defaults - item.type)
        val set = mutableMapOf<ComponentType, Any>()
        for (component in changes.overrides) {
            val type = component.address().type
            val default = standard[type]
            if (default == component) continue
            val form = of(component)
            if (default == null || inDefaults.of(default) != form) set[type] = form
        }
        return Changes(set, changes.removed intersect types)
    }

    private fun of(component: ItemComponent): Any =
        when (component) {
            is CustomName -> component.text.look()
            is ItemName -> component.text.look()
            is Lore -> component.lines.map { it.look() }
            else -> holding(component)
        }

    /** What [component] is apart from the items inside it, and what each of those comes to. */
    private fun holding(component: ItemComponent): Any {
        val held = component.held()
        if (held.isEmpty()) return component
        return Holding(component.mapHeld { _, _ -> NO_ITEM }, held.mapValues { (_, item) -> held(item) })
    }

    private fun held(item: Item): Any = if (item is MinecraftItem) Held(item.type, item.amount, of(item)) else item

    private data class Changes(
        val set: Map<ComponentType, Any>,
        val removed: Set<ComponentType>,
    )

    private data class Holding(
        val component: ItemComponent,
        val held: Map<String, Any>,
    )

    /** An item inside another. How many there are is part of what the outer one is. */
    private data class Held(
        val type: ItemType,
        val amount: Int,
        val form: Any,
    )
}

/** Stands where an item was that is compared on its own. */
private val NO_ITEM = MinecraftItem(ItemType.of("air"))

/** The defaults, by [of], of every type of item inside this one, those a type holds by default included. */
fun MinecraftItem.heldDefaults(of: (ItemType) -> ItemDefaults): Map<ItemType, ItemDefaults> {
    val found = LinkedHashMap<ItemType, ItemDefaults>()

    fun visit(components: Set<ItemComponent>) {
        for (item in components.flatMap { it.held().values }.filterIsInstance<MinecraftItem>()) {
            if (item.type !in found) {
                val own = of(item.type)
                found[item.type] = own
                visit(own.components)
            }
            visit(item.components.own())
        }
    }
    visit(components.own())
    visit(of(type).components)
    return found
}
