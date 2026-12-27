package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.player.HasPotionEffects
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

/** Takes every effect of type [effect] from the player, and goes on as well when they have none. */
@TypewriterType(id = "89581407a3c8404fb3011a5b3b24a028")
@TypewriterDisplay(
    name = "Remove Potion Effect Action",
    description = "Takes a potion effect from the player.",
    icon = "mdi:flask-empty-off",
    color = Color.Hex.RED,
)
class RemovePotionEffectActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<EntryInput> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val effect: Var<PotionEffectType, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<RemovePotionEffectActionEntry>.remove(player: HasPotionEffects) = conclude(player.removeEffect(effect()))
