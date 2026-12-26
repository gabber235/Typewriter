package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.minecraft.player.HasPotionEffects
import com.typewritermc.engine.minecraft.player.PotionEffect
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

/** Gives the player [effect], and is refused when they have a stronger one of its type. */
@TypewriterType(id = "11b66b51827b4643a2ce8cbb04b17268")
@TypewriterDisplay(
    name = "Add Potion Effect Action",
    description = "Gives the player a potion effect.",
    icon = "fa6-solid:flask-vial",
    color = Color.Hex.RED,
)
class AddPotionEffectActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>,
    val effect: Var<PotionEffect, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

@Rule
suspend fun Triggered<AddPotionEffectActionEntry>.add(player: HasPotionEffects) = conclude(player.addEffect(effect()))
