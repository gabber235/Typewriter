package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.refuse
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.minecraft.player.TakeResult
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.Produces
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Takes exactly [amount] of the items [matches] accepts, or refuses when the player has fewer. */
@TypewriterType(id = "01a2ae2fe41f7d5baf3264df92577ce0")
@TypewriterDisplay(
    name = "Remove Item Action",
    description = "Takes an exact amount of the items a formula recognises, from any slot. With too few of them, nothing is taken.",
    icon = "icomoon-free:user-minus",
    color = Color.Hex.RED,
)
class RemoveItemActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<EntryInput> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    @Produces(RemovedItems::class)
    override val triggers: List<Link> = emptyList(),
    val matches: Var<(item: FoundItem) -> Boolean, InteractionContext>,
    val amount: Var<Int, InteractionContext> = Var.Value(1),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<RemoveItemActionEntry>.take(player: HasInventory) =
    when (val result = player.take(amount(), matches())) {
        is TakeResult.Taken -> complete(RemoveItemActionEntryOutputs.removedItems.of(RemovedItems(result.count)))
        is TakeResult.Refused -> refuse(result.message)
    }

/** What a creator starts from when adding a removal. */
object RemoveItemAuthoring : Authoring {
    val remove = RemoveItemActionEntryDefinition.rules { amount { initialize { 1 } } }
}
