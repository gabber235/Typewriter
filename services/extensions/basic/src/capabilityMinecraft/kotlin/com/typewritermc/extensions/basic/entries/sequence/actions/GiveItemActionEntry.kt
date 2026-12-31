package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.about
import com.typewritermc.presentation.formulaSource
import com.typewritermc.presentation.summary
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
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val item: Var<Item, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<GiveItemActionEntry>.give(player: HasInventory) = conclude(player.give(item()))

object GiveItemActionEntryAbout : Authoring {
    val about = GiveItemActionEntryDefinition.about { summary(item.input.formulaSource()) }
}
