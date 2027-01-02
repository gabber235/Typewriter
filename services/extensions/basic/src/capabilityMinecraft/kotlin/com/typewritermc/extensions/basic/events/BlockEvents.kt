package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.block.BlockState
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.player.Hand
import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.Direction
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.events.CancelableEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// What players do to blocks. Every field is what it was when the event happened, so a condition never waits for a value and
// a later step still reads the block that was broken. `hands`, and any item, is null when Typewriter cannot fully read it.

/** [protagonist] broke [block] at [location] while holding [hands]; denying it keeps the block. */
@TypewriterType(id = BLOCK_BREAK_TYPE_ID)
@TypewriterDisplay(
    name = "On block break",
    description = "A player breaks a block. You can check what they hold in each hand.",
    icon = "mingcute:pickax-fill",
    color = Color.Hex.YELLOW,
)
data class BlockBreak(
    val protagonist: Protagonist,
    val block: BlockState,
    val location: BlockLocation,
    val hands: Hands?,
) : CancelableEvent

/**
 * [protagonist] placed [block] at [location], where [replaced] was, on the block at [against], with the [item] in their [hand].
 * A block of several parts, such as a door, is placed once. Denying it puts [replaced] back.
 */
@TypewriterType(id = BLOCK_PLACE_TYPE_ID)
@TypewriterDisplay(
    name = "On block place",
    description = "A player places a block where they can build.",
    icon = "fluent:cube-add-20-filled",
    color = Color.Hex.YELLOW,
)
data class BlockPlace(
    val protagonist: Protagonist,
    val block: BlockState,
    val location: BlockLocation,
    val replaced: BlockState,
    val against: BlockLocation,
    val hand: Hand,
    val item: FoundItem?,
) : CancelableEvent

/** How a player touches the world. [Physical] is stepping on something, such as a pressure plate or farmland. */
@TypewriterType(id = INTERACTION_TYPE_TYPE_ID)
enum class InteractionType { LeftClick, RightClick, Physical }

/** The [block] at [location] that a click hit on its [side]. */
@TypewriterType(id = CLICKED_BLOCK_TYPE_ID)
data class ClickedBlock(
    val block: BlockState,
    val location: BlockLocation,
    val side: Direction?,
)

/**
 * [protagonist] clicked, in the air or on the block [clicked], or stepped on it, while standing at [position]. One click is one
 * event, whichever hands the game tries it with: [hand] is the first of them, and null for a step. Denying it stops all
 * the click would do, with either hand.
 */
@TypewriterType(id = INTERACT_TYPE_ID)
@TypewriterDisplay(
    name = "On interact",
    description = "A player clicks in the air, clicks a block or steps on a pressure plate.",
    icon = "hugeicons:touch-interaction-02",
    color = Color.Hex.YELLOW,
)
data class Interact(
    val protagonist: Protagonist,
    val type: InteractionType,
    val hand: Hand?,
    val clicked: ClickedBlock?,
    val position: Position,
    val sneaking: Boolean,
    val hands: Hands?,
) : CancelableEvent

/**
 * [protagonist] clicked [block] at [location] on its [side], or stepped on it. One click is one event, as for [Interact].
 * Denying it stops all the click would do, with either hand.
 */
@TypewriterType(id = INTERACT_BLOCK_TYPE_ID)
@TypewriterDisplay(
    name = "On interact with block",
    description = "A player clicks a block or steps on it.",
    icon = "mingcute:finger-tap-fill",
    color = Color.Hex.YELLOW,
)
data class InteractBlock(
    val protagonist: Protagonist,
    val type: InteractionType,
    val hand: Hand?,
    val block: BlockState,
    val location: BlockLocation,
    val side: Direction?,
    val sneaking: Boolean,
    val hands: Hands?,
) : CancelableEvent

const val BLOCK_BREAK_TYPE_ID = "475e1dc22530469b8eed295a8581f03e"
const val BLOCK_PLACE_TYPE_ID = "9e4c23d6ad2d49139ee192353d4bf037"
const val INTERACTION_TYPE_TYPE_ID = "8ac03c62271441afa3ab71ee5ef3b7de"
const val CLICKED_BLOCK_TYPE_ID = "60b675513361466d8c7db6e6d81a2301"
const val INTERACT_TYPE_ID = "442f99aa66c846798e45f7ab472f6963"
const val INTERACT_BLOCK_TYPE_ID = "8bfefed18afe49f1b40692686fee5e6d"
