package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.minecraft.player.Hand
import com.typewritermc.engine.paper.PaperClicks
import com.typewritermc.engine.paper.PaperEventPolicy
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.found
import com.typewritermc.engine.paper.heldBy
import com.typewritermc.engine.paper.isFullyCancelled
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.engine.paper.place
import com.typewritermc.engine.paper.position
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.engine.paper.side
import com.typewritermc.engine.paper.typed
import com.typewritermc.events.Event
import com.typewritermc.events.Outcome
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.events.BlockBreak
import com.typewritermc.extensions.basic.events.BlockPlace
import com.typewritermc.extensions.basic.events.ClickedBlock
import com.typewritermc.extensions.basic.events.Interact
import com.typewritermc.extensions.basic.events.InteractBlock
import com.typewritermc.extensions.basic.events.InteractionType
import org.bukkit.event.EventPriority
import org.bukkit.event.block.Action
import org.bukkit.event.block.BlockBreakEvent
import org.bukkit.event.block.BlockPlaceEvent
import org.bukkit.event.player.PlayerInteractEvent
import kotlin.reflect.KClass
import org.bukkit.event.Event as PaperEvent

/** Reports every block a player breaks; a denied break leaves the block. */
class BlockBreakSource(
    paper: PaperEvents,
    stacks: PaperStacks,
) : Source<BlockBreak, Unit> by paper.source(
        BlockBreakEvent::class,
        BlockBreak::class,
        { player },
        causedBy = { player },
        convert = { BlockBreak(player.protagonist, block.blockData.typed, block.place, stacks.heldBy(player)) },
    )

/** Reports every block a player places. Paper also raises the event where the player may not build and then undoes the block. */
class BlockPlaceSource(
    paper: PaperEvents,
    items: PaperItems,
) : Source<BlockPlace, Unit> by paper.source(
        BlockPlaceEvent::class,
        BlockPlace::class,
        { player },
        causedBy = { player },
        convert = {
            if (canBuild()) {
                BlockPlace(
                    protagonist = player.protagonist,
                    block = blockPlaced.blockData.typed,
                    location = blockPlaced.place,
                    replaced = blockReplacedState.blockData.typed,
                    against = blockAgainst.place,
                    hand = hand.typed ?: Hand.Main,
                    item = items.found(itemInHand),
                )
            } else {
                null
            }
        },
    )

/**
 * Reports every click on a block and every step on one, once per click. It decides before [InteractSource], so a click
 * denied here is no [Interact] any more.
 */
class InteractBlockSource(
    paper: PaperEvents,
    stacks: PaperStacks,
) : Source<InteractBlock, Unit> by paper.clickSource(
        InteractBlock::class,
        EventPriority.NORMAL,
        cancelled = { useInteractedBlock() == PaperEvent.Result.DENY },
        convert = {
            clicked?.let {
                InteractBlock(
                    protagonist = player.protagonist,
                    type = action.typed,
                    hand = hand?.typed,
                    block = it.block,
                    location = it.location,
                    side = it.side,
                    sneaking = player.isSneaking,
                    hands = stacks.heldBy(player),
                )
            }
        },
    )

/** Reports every click, in the air too, and every step on a block, once per click. */
class InteractSource(
    paper: PaperEvents,
    stacks: PaperStacks,
) : Source<Interact, Unit> by paper.clickSource(
        Interact::class,
        EventPriority.HIGH,
        cancelled = { isFullyCancelled },
        convert = {
            Interact(
                protagonist = player.protagonist,
                type = action.typed,
                hand = hand?.typed,
                clicked = clicked,
                position = player.location.position,
                sneaking = player.isSneaking,
                hands = stacks.heldBy(player),
            )
        },
    )

/**
 * The source of [event] from what starts a click, unless it is [cancelled] already. A denied click does nothing with
 * either hand. It asks [cancelled] itself, because Paper calls every click in the air cancelled.
 */
private fun <E : Event> PaperEvents.clickSource(
    event: KClass<E>,
    priority: EventPriority,
    cancelled: PlayerInteractEvent.() -> Boolean,
    convert: PlayerInteractEvent.() -> E?,
): Source<E, Unit> {
    val clicks = PaperClicks()
    return playerSource(
        PlayerInteractEvent::class,
        event,
        // A step on a block, such as a pressure plate, is no click of the player.
        causedBy = { player.takeUnless { action == Action.PHYSICAL } },
        policy = PaperEventPolicy(priority, ignoreCancelled = false),
        apply = { if (it is Outcome.Denied) clicks.denied(this) },
        convert = {
            val starts = clicks.starts(this, mainHandEmpty = player.inventory.itemInMainHand.isEmpty)
            if (starts && !cancelled(this)) convert(this) else null
        },
    )
}

private val PlayerInteractEvent.clicked: ClickedBlock?
    get() = clickedBlock?.let { ClickedBlock(it.blockData.typed, it.place, blockFace.side) }

private val Action.typed: InteractionType
    get() =
        when (this) {
            Action.LEFT_CLICK_AIR, Action.LEFT_CLICK_BLOCK -> InteractionType.LeftClick
            Action.RIGHT_CLICK_AIR, Action.RIGHT_CLICK_BLOCK -> InteractionType.RightClick
            Action.PHYSICAL -> InteractionType.Physical
        }
