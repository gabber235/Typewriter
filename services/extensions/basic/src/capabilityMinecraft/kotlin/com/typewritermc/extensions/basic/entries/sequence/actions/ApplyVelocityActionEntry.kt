package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.minecraft.player.CanMove
import com.typewritermc.engine.minecraft.space.Vec3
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

/** Adds [velocity], in blocks per tick, to how the player moves, and goes on once the game sent the push to them. */
@TypewriterType(id = "aadb3b9fcbcc442593dbab65422f34ed")
@TypewriterDisplay(
    name = "Apply Velocity Action",
    description = "Pushes the player, on top of how they already move.",
    icon = "fa-solid:wind",
    color = Color.Hex.RED,
)
class ApplyVelocityActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val velocity: Var<Vec3, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<ApplyVelocityActionEntry>.push(player: CanMove) = conclude(player.push(velocity()))

object ApplyVelocityActionEntryAbout : Authoring {
    val about = ApplyVelocityActionEntryDefinition.about { summary(velocity.input.formulaSource()) }
}
