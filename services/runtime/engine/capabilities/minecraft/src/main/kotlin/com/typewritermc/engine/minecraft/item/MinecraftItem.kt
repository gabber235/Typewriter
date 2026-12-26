package com.typewritermc.engine.minecraft.item

import com.typewritermc.configuration.default
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.types.TypewriterType

/** A stack as Minecraft describes it: its [type], how many, and what its [components] change. */
@TypewriterType(id = MINECRAFT_ITEM_TYPE_ID)
data class MinecraftItem(
    val type: ItemType,
    override val amount: Int = 1,
    val components: ItemComponents = ItemComponents.Inherited(),
) : Item {
    init {
        require(amount in 1..MAX_STACK) { "A stack holds 1 to $MAX_STACK items, not $amount." }
        require(depth() <= MAX_ITEM_NESTING) { "Items can hold items at most $MAX_ITEM_NESTING deep." }
    }

    override fun withAmount(amount: Int): MinecraftItem = copy(amount = amount)

    override fun mismatches(version: GameVersion): List<ItemMismatch> = components.own().flatMap { it.mismatches(version) }

    private fun ItemComponent.mismatches(version: GameVersion): List<ItemMismatch> {
        val key = address().type.key
        val availability = address().availability
        if (version !in availability) return listOf(ItemMismatch(listOf(key), availability.refusal(version)))
        val inside =
            held().flatMap { (place, item) ->
                item.mismatches(version).map { it.copy(path = listOf(key, place) + it.path) }
            }
        return limits(version, components).map { ItemMismatch(listOf(key), it) } + inside
    }

    /** This item and the most items inside each other below it. A plugin's item is opaque, so it counts as one. */
    private fun depth(): Int {
        val held = components.own().flatMap { it.held().values }
        return 1 + (held.maxOfOrNull { (it as? MinecraftItem)?.depth() ?: 1 } ?: 0)
    }
}

internal fun Availability.refusal(version: GameVersion): String =
    if (version < since) "It needs Minecraft $since or newer." else "Minecraft $before no longer has it."

/** What a new item starts from, also when a formula leaves these out. */
object MinecraftItemAuthoring : Authoring {
    val rules =
        MinecraftItemDefinition.rules {
            amount { default(1) }
            components { default(NO_CHANGES) }
        }
}

private val NO_CHANGES: ItemComponents = ItemComponents.Inherited()

private const val MAX_STACK = 99

/** As deep as bundles can go in the game, where each one weighs a sixteenth of the bundle around it. */
const val MAX_ITEM_NESTING = 16

const val MINECRAFT_ITEM_TYPE_ID = "01a2ad93a96171bdb6132e071b884e6e"
