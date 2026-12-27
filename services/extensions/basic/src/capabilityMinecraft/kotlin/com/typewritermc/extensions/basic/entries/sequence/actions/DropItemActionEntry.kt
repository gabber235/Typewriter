package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Drops [item] at the location [at], or where the player stands without one. */
@TypewriterType(id = "01a2ae2fe41f73ea9bdfb6d75d08c704")
@TypewriterDisplay(
    name = "Drop Item Action",
    description = "Drops an item in the world, at a place or where the player stands.",
    icon = "fa-brands:dropbox",
    color = Color.Hex.RED,
)
class DropItemActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<EntryInput> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val item: Var<Item, InteractionContext>,
    val at: Var<Location?, InteractionContext> = Var.Value(null),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<DropItemActionEntry>.drop(player: HasInventory) = conclude(player.drop(item(), at()))
