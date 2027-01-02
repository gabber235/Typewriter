package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** An action with no work of its own: it goes on through its links, and from node 6 applies its changes first. */
@TypewriterType(id = "01a20277-8bab-7485-b441-9f0753de9080")
@TypewriterDisplay(
    name = "Simple Action",
    description = "Applies your changes and follows the links.",
    icon = "heroicons:bolt-16-solid",
    color = Color.Hex.RED,
)
class SimpleActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

/** Continues the chain through every link of the action. */
@Rule
suspend fun Triggered<SimpleActionEntry>.proceed() = complete()
