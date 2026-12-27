package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.minecraft.player.CanBurn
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
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/** Burns the player for [duration], in place of any fire they have. */
@TypewriterType(id = "5d4c382b7a60466b9cffdf7b3796ff6e")
@TypewriterDisplay(
    name = "Burn Player Action",
    description = "Sets the player on fire for a while. No time at all puts the fire out.",
    icon = "mdi:fire",
    color = Color.Hex.RED,
)
class BurnPlayerActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>,
    val duration: Var<Duration, InteractionContext> = Var.Value(1.seconds),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

@Rule
suspend fun Triggered<BurnPlayerActionEntry>.burn(player: CanBurn) = conclude(player.burn(duration()))

/** What a creator starts from when adding a burn. */
object BurnPlayerAuthoring : Authoring {
    val burn = BurnPlayerActionEntryDefinition.rules { duration { initialize { 1.seconds } } }
}
