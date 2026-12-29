package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.events.OfProtagonist
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.game.FOR_A_PLAYER
import com.typewritermc.game.GameValue
import com.typewritermc.game.ownOf
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.stored.Key
import com.typewritermc.types.Type
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.integerScalar
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.IntegerWidth

/** The items in a hotbar by the number of their slot, 1 to 9 from the left. An empty slot has none. */
@TypewriterType(id = "4b8e2d17c96f4a35b07d5e81fa2c6093")
data class Hotbar(
    val items: Map<Int, Item>,
)

/** The items [protagonist] has in their hotbar once no override shows others. It has no value while the player is not on this server. */
@TypewriterType(id = "a31c7f5092be4d68953e0b4fd7861ac2")
data class OwnHotbar(
    @Key val protagonist: Protagonist,
    val value: Hotbar,
) : Live

/** The item in one slot of the hotbar of a player, 1 to 9 from the left. */
@TypewriterType(id = "d69f04a8b1734e2cae57c2830f1b9d45")
@TypewriterDisplay(
    name = "Hotbar",
    description = "The item in one slot of a player's hotbar, 1 to 9 from the left. Their own item is kept and comes back.",
    icon = "mdi:view-column-outline",
    color = "#6D4C41",
)
data class PlayerHotbar(
    override val name: String = "hotbar",
    override val keys: List<Parameter> = FOR_A_PLAYER + Parameter("slot", Type(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)),
    override val holds: OneValue<Item?> = ownOf("ownHotbar.at(slot)"),
) : GameValue

@TypewriterFormulaProvider
object HotbarFormulas {
    /** The item in [slot], 1 to 9 from the left, or null when that is empty. */
    fun Hotbar.at(slot: Int): Item? = items[slot]
}

/** A live player whose hotbar can hold other items for a while. */
interface HasHotbar : OfProtagonist {
    /**
     * Puts [items] in the hotbar by the number of their slot, 1 to 9, and gives back the player's own item in every other
     * slot. The player cannot move these items, drop them or put them away.
     */
    suspend fun lendHotbar(items: Map<Int, Item>)
}
