package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.minecraft.item.InventorySlot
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

/** Puts [item] in [slot], in place of what is there. */
@TypewriterType(id = "01a2ae2fe41f7de481768b89cf975b36")
@TypewriterDisplay(
    name = "Set Item Action",
    description = "Replaces whatever is in the chosen slot of the player's inventory.",
    icon = "fluent:tray-item-add-24-filled",
    color = Color.Hex.RED,
)
class SetItemActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val item: Var<Item, InteractionContext>,
    val slot: Var<InventorySlot, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<SetItemActionEntry>.put(player: HasInventory) = conclude(player.put(item(), slot()))

object SetItemActionEntryAbout : Authoring {
    val about = SetItemActionEntryDefinition.about { summary(item.input.formulaSource()) }
}
