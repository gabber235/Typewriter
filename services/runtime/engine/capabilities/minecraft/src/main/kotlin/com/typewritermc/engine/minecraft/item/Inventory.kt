package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.item.ItemFormulas.isLike
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Mirror
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * A stack somebody has in the game. [stack] holds everything about it, such as its damage, its name and its plugin tags.
 * [plugin] is what the plugin that made it says it is, or null when no plugin here recognises it. [defaults] is what its
 * server gives every item of its type, and [heldDefaults] what it gives the types of the items inside.
 */
@TypewriterType(id = FOUND_ITEM_TYPE_ID)
data class FoundItem(
    val stack: MinecraftItem,
    val plugin: Item? = null,
    val defaults: ItemDefaults = ItemDefaults(),
    val heldDefaults: Map<ItemType, ItemDefaults> = emptyMap(),
)

/**
 * The components one server gives an item type by itself. [unread] has the ones the type also has, but whose value
 * Typewriter cannot read.
 */
@TypewriterType(id = ITEM_DEFAULTS_TYPE_ID)
data class ItemDefaults(
    val components: Set<ItemComponent> = emptySet(),
    val unread: Set<ComponentType> = emptySet(),
)

/** A place in a player's inventory. */
@TypewriterType(id = INVENTORY_SLOT_TYPE_ID)
sealed interface InventorySlot {
    /** Slot [index] of the hotbar, 0 to 8, or of the three rows above it, 9 to 35. */
    @TypewriterDisplay(
        name = "Numbered slot",
        description = "A numbered slot: 0 to 8 is the hotbar, 9 to 35 the rows above it.",
        icon = "mdi:grid",
    )
    data class Storage(
        val index: Int,
    ) : InventorySlot {
        init {
            require(index in 0..LAST) { "An inventory has the slots 0 to $LAST, not $index." }
        }

        private companion object {
            const val LAST = 35
        }
    }

    /** The hotbar slot the player has selected. */
    @TypewriterDisplay(description = "The hotbar slot the player has selected.", icon = "mdi:hand-front-right-outline")
    data object MainHand : InventorySlot

    @TypewriterDisplay(description = "The slot for the other hand, such as for a shield.", icon = "mdi:hand-back-left-outline")
    data object OffHand : InventorySlot

    @TypewriterDisplay(description = "What the player wears on their head.", icon = "mdi:hard-hat")
    data object Helmet : InventorySlot

    @TypewriterDisplay(description = "What the player wears on their chest.", icon = "mdi:tshirt-crew-outline")
    data object Chestplate : InventorySlot

    @TypewriterDisplay(description = "What the player wears on their legs.", icon = "mdi:human-male")
    data object Leggings : InventorySlot

    @TypewriterDisplay(description = "What the player wears on their feet.", icon = "mdi:shoe-sneaker")
    data object Boots : InventorySlot
}

/** The [item] in one [slot]. */
@TypewriterType(id = FILLED_SLOT_TYPE_ID)
data class FilledSlot(
    val slot: InventorySlot,
    val item: FoundItem,
)

/**
 * All a player carries, armor and off hand included. [unreadable] has the slots whose item Typewriter cannot fully read.
 * A count leaves those out, since nobody can tell what they are, so it can be lower than what the player has.
 */
@TypewriterType(id = INVENTORY_TYPE_ID)
data class Inventory(
    val filled: List<FilledSlot>,
    val unreadable: List<InventorySlot> = emptyList(),
)

/** What a player holds in both hands at one moment. An empty hand is null. */
@TypewriterType(id = HANDS_TYPE_ID)
data class Hands(
    val main: FoundItem?,
    val off: FoundItem?,
)

/** What a player carries now. It has no value while the player is not on this server. */
typealias PlayerInventory = Mirror<Protagonist, Inventory>

/**
 * What a player holds now. It has no value while the player is not on this server, or while Typewriter cannot fully read
 * an item in one of the hands.
 */
typealias PlayerHands = Mirror<Protagonist, Hands>

/** Counting and recognising what a player has. */
@TypewriterFormulaProvider
object InventoryFormulas {
    /** How many items in here [matches] accepts, over all stacks. */
    @TypewriterFormulaName("count")
    fun Inventory.countOf(matches: (FoundItem) -> Boolean): Int = filled.filter { matches(it.item) }.sumOf { it.item.stack.amount }

    /**
     * Whether this is the same item as [other] in every detail but its amount, as the game or as its plugin describes it.
     * It compares what both are on the server that has this stack, so it does not matter whether [other] writes out the
     * defaults of its type or leaves them to the server. The same goes for the items inside, whose amounts do count.
     */
    @TypewriterFormulaName("isLike")
    fun FoundItem.isAlike(other: Item): Boolean = (other is MinecraftItem && isStackOf(other)) || plugin?.isLike(other) == true
}

private fun FoundItem.isStackOf(other: MinecraftItem): Boolean {
    if (stack.type != other.type) return false
    val forms = ItemForms(heldDefaults + (stack.type to defaults))
    return forms.of(stack) == forms.of(other)
}

/** Everything an item with these components has where its type has these [defaults], which are equal for equal items. */
fun ItemComponents.on(defaults: ItemDefaults): ItemDefaults {
    val standard = defaults.components.associateBy { it.address().type }
    val changes = over(standard.keys + defaults.unread)
    val changed = changes.removed + changes.overrides.map { it.address().type }
    return ItemDefaults((standard - changed).values.toSet() + changes.overrides, defaults.unread - changed)
}

const val FOUND_ITEM_TYPE_ID = "01a2ae2fe41f72fcbff356480b114743"
const val ITEM_DEFAULTS_TYPE_ID = "01a2ae37ed007f038e1f1834e0a7e0df"
const val INVENTORY_SLOT_TYPE_ID = "01a2ae2fe41f7c76a2fadab0b8204849"
const val FILLED_SLOT_TYPE_ID = "01a2ae2fe41f720a93cc2e731139eb3d"
const val INVENTORY_TYPE_ID = "01a2ae2fe41f7cccbd1323a4fdfd674f"
const val HANDS_TYPE_ID = "01a2ae2fe41f747e96d4bc454c48b7f5"
