package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.block.BlockState
import com.typewritermc.engine.minecraft.block.BlockStateFormulas.blockState
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.player.Hand
import com.typewritermc.engine.paper.item.InspectedStack
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import org.bukkit.block.data.BlockData
import org.bukkit.entity.Player
import org.bukkit.inventory.EquipmentSlot
import org.bukkit.inventory.ItemStack

// What a Paper event is about as Typewriter's values, copied while the event happens, so nothing later changes them.

val BlockData.typed: BlockState get() = blockState(asString)

/** The hand this names, or null for a slot that is no hand. */
val EquipmentSlot.typed: Hand?
    get() =
        when (this) {
            EquipmentSlot.HAND -> Hand.Main
            EquipmentSlot.OFF_HAND -> Hand.Off
            else -> null
        }

/** What [stack] is, or null when Typewriter cannot fully read it. */
fun PaperItems.found(stack: ItemStack): FoundItem? = (inspect(stack) as? InspectedStack.Exact)?.item

/** What [player] holds now, or null when Typewriter cannot fully read an item in one of the hands. Main thread only. */
fun PaperStacks.heldBy(player: Player): Hands? = hands(player)
