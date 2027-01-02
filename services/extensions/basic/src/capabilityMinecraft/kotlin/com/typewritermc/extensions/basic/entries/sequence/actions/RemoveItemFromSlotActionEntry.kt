package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.refuse
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.minecraft.player.TakeResult
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.expression.literal
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Produces
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.invoke
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Takes exactly [amount] from [slot], or the whole stack without one, when [matches] accepts the item there. */
@TypewriterType(id = "01a2ae2fe41f7c50b86b33e633aa159b")
@TypewriterDisplay(
    name = "Remove Item From Slot Action",
    description = "Takes the item in one slot when a formula recognises it. Without an amount it takes the whole stack.",
    icon = "icomoon-free:user-minus",
    color = Color.Hex.RED,
)
class RemoveItemFromSlotActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    @Produces(RemovedItems::class)
    override val triggers: List<Link> = emptyList(),
    val slot: Var<InventorySlot, InteractionContext>,
    val matches: Var<(item: FoundItem) -> Boolean, InteractionContext>,
    val amount: Var<Int?, InteractionContext> = Var.Value(null),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<RemoveItemFromSlotActionEntry>.take(player: HasInventory) =
    when (val result = player.takeFrom(slot(), amount(), matches())) {
        is TakeResult.Taken -> complete(RemoveItemFromSlotActionEntryOutputs.removedItems.of(RemovedItems(result.count)))
        is TakeResult.Refused -> refuse(result.message)
    }

object RemoveItemFromSlotActionEntryAuthoring : Authoring {
    val steps =
        RemoveItemFromSlotActionEntryDefinition.entryInspector {
            EntrySteps.own {
                slot { label("Slot") }
                matches { label("Matches") }
                amount {
                    label("Amount")
                    description(literal("Without an amount, it takes the whole stack."))
                }
            }
        }
}
