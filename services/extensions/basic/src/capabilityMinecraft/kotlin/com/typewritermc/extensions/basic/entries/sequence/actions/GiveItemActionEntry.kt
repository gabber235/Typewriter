package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Gives the player all of [item], or refuses when it does not fit. */
@TypewriterType(id = "01a2ae2fe41f7895b89372ed58cba73a")
@TypewriterDisplay(
    name = "Give Item Action",
    description = "Gives the player all of an item. With too little room in the inventory, nothing is given.",
    icon = "streamline:give-gift-solid",
    color = Color.Hex.RED,
)
class GiveItemActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>,
    val item: Var<Item, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

@Rule
suspend fun Triggered<GiveItemActionEntry>.give(player: HasInventory) = conclude(player.give(item()))
