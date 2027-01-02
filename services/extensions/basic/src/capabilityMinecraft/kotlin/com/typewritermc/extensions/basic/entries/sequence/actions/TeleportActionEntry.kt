package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.minecraft.player.CanMove
import com.typewritermc.engine.minecraft.space.WorldPoint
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

/**
 * Moves the player to [to] and goes on once they arrived, so what follows happens there. A `Position` also turns them the
 * way it faces, and a `Location` leaves them facing the way they do.
 */
@TypewriterType(id = "9fd3f20eac9c449f8a3185cee4a54423")
@TypewriterDisplay(
    name = "Teleport Action",
    description = "Moves the player to a new spot. Choose a direction to turn them as well.",
    icon = "teenyicons:google-streetview-solid",
    color = Color.Hex.RED,
)
class TeleportActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val to: Var<WorldPoint, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<TeleportActionEntry>.teleport(player: CanMove) = conclude(player.teleport(to()))

object TeleportActionEntryAbout : Authoring {
    val about = TeleportActionEntryDefinition.about { summary(to.input.formulaSource()) }
}
