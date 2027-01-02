package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.key.Recipe
import com.typewritermc.engine.minecraft.player.Hand
import com.typewritermc.events.CancelableEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// What players do with items. Every field is what it was when the event happened. An item is null when Typewriter cannot
// fully read it, so such an item never passes for another one.

/** [protagonist] ate or drank the [item] in their [hand]; denying it keeps the item and its effects from them. */
@TypewriterType(id = CONSUME_ITEM_TYPE_ID)
@TypewriterDisplay(
    name = "On item consume",
    description = "A player eats or drinks an item.",
    icon = "game-icons:eating",
    color = Color.Hex.YELLOW,
)
data class ConsumeItem(
    val protagonist: Protagonist,
    val item: FoundItem?,
    val hand: Hand,
) : CancelableEvent

/**
 * [protagonist] took [item] from a crafting grid, as one craft of [recipe] gives it. [amount] is how many items the click makes
 * in all, which is more than one craft for a shift click. Denying it leaves the ingredients in the grid.
 */
@TypewriterType(id = CRAFT_ITEM_TYPE_ID)
@TypewriterDisplay(
    name = "On item craft",
    description = "A player crafts an item. You can check how many they make.",
    icon = "mdi:hammer-wrench",
    color = Color.Hex.YELLOW,
)
data class CraftItem(
    val protagonist: Protagonist,
    val item: FoundItem?,
    val amount: Int,
    val recipe: Recipe?,
) : CancelableEvent

/** [protagonist] dropped [item]; denying it returns the item to them. */
@TypewriterType(id = DROP_ITEM_TYPE_ID)
@TypewriterDisplay(
    name = "On item drop",
    description = "A player drops an item.",
    icon = "mage:box-3d-minus-fill",
    color = Color.Hex.YELLOW,
)
data class DropItem(
    val protagonist: Protagonist,
    val item: FoundItem?,
) : CancelableEvent

/** [protagonist] picked up [item], as much of it as they had room for, and [left] stay on the ground; denying it leaves it all there. */
@TypewriterType(id = PICKUP_ITEM_TYPE_ID)
@TypewriterDisplay(
    name = "On item pickup",
    description = "A player picks up items. You can check how many stay on the ground.",
    icon = "fa6-solid:hand-holding-medical",
    color = Color.Hex.YELLOW,
)
data class PickupItem(
    val protagonist: Protagonist,
    val item: FoundItem?,
    val left: Int,
) : CancelableEvent

/** [protagonist] fished up [caught] with the rod in [hand], while holding [hands]; denying it keeps the catch from them. */
@TypewriterType(id = FISH_TYPE_ID)
@TypewriterDisplay(
    name = "On fish",
    description = "A player reels in a fish or another item.",
    icon = "mdi:fish",
    color = Color.Hex.YELLOW,
)
data class Fish(
    val protagonist: Protagonist,
    val caught: FoundItem?,
    val hand: Hand?,
    val hands: Hands?,
) : CancelableEvent

const val CONSUME_ITEM_TYPE_ID = "4bb70aa3ab4846548d326b80288db7b6"
const val CRAFT_ITEM_TYPE_ID = "c1656d037cca40bfa910e8b35fd90fc0"
const val DROP_ITEM_TYPE_ID = "a9b6687832184f58bcb7879619359a7d"
const val PICKUP_ITEM_TYPE_ID = "1e3a766279a64be99a24c3239a543687"
const val FISH_TYPE_ID = "49b2c62779e0457eb4922b73091aeb78"
