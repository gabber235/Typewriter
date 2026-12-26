package com.typewritermc.extensions.basic.paper

import com.typewritermc.authoring.BoundPath
import com.typewritermc.engine.minecraft.space.BlockFormulas.block
import com.typewritermc.engine.minecraft.space.BlockFormulas.center
import com.typewritermc.engine.minecraft.space.BlockFormulas.topCenter
import com.typewritermc.engine.minecraft.space.PlaceFormulas.location
import com.typewritermc.engine.minecraft.space.PlaceFormulas.with
import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.engine.paper.PaperSample
import com.typewritermc.engine.paper.Sampled
import com.typewritermc.events.EventReason
import com.typewritermc.events.Rule
import com.typewritermc.events.fill
import com.typewritermc.events.unavailable
import com.typewritermc.extensions.basic.fields.UseBlockAtFeet
import com.typewritermc.extensions.basic.fields.UseCentredPosition
import com.typewritermc.extensions.basic.fields.UseHeldItem
import com.typewritermc.extensions.basic.fields.UseHeldItemWithDefaults
import com.typewritermc.extensions.basic.fields.UseLocation
import com.typewritermc.extensions.basic.fields.UseOffhandItem
import com.typewritermc.extensions.basic.fields.UseOffhandItemWithDefaults
import com.typewritermc.extensions.basic.fields.UsePosition
import com.typewritermc.extensions.basic.fields.UseRotation
import com.typewritermc.extensions.basic.fields.UseTargetedBlock
import com.typewritermc.extensions.basic.fields.UseTargetedCentre
import com.typewritermc.extensions.basic.fields.UseTargetedTop
import com.typewritermc.extensions.basic.fields.centred
import org.bukkit.inventory.EquipmentSlot

@Rule
suspend fun UsePosition.givePosition(player: PaperSample) = into.take(player) { position }

@Rule
suspend fun UseCentredPosition.giveCentredPosition(player: PaperSample) = into.take(player) { position.centred }

@Rule
suspend fun UseTargetedTop.giveTargetedTop(player: PaperSample) = into.take(player) { targetBlock?.block?.topCenter?.with(rotation) }

@Rule
suspend fun UseLocation.giveLocation(player: PaperSample) = into.take(player) { position.location }

@Rule
suspend fun UseTargetedCentre.giveTargetedCentre(player: PaperSample) = into.take(player) { targetBlock?.block?.center }

@Rule
suspend fun UseTargetedBlock.giveTargetedBlock(player: PaperSample) = into.take(player) { targetBlock?.block }

@Rule
suspend fun UseBlockAtFeet.giveBlockAtFeet(player: PaperSample) = into.take(player) { position.block }

@Rule
suspend fun UseRotation.giveRotation(player: PaperSample) = into.take(player) { rotation }

@Rule
suspend fun UseHeldItem.giveHeldItem(player: PaperSample) = into.take(player.item(EquipmentSlot.HAND))

@Rule
suspend fun UseOffhandItem.giveOffhandItem(player: PaperSample) = into.take(player.item(EquipmentSlot.OFF_HAND))

@Rule
suspend fun UseHeldItemWithDefaults.giveHeldItemWithDefaults(player: PaperSample) = into.take(player.itemWithDefaults(EquipmentSlot.HAND))

@Rule
suspend fun UseOffhandItemWithDefaults.giveOffhandItemWithDefaults(player: PaperSample) =
    into.take(player.itemWithDefaults(EquipmentSlot.OFF_HAND))

/** Fills this field with the place [look] finds. Only looking at no block finds none. */
private suspend fun <Place : Any> BoundPath<Place>.take(
    player: PaperSample,
    look: PaperPlayerState.() -> Place?,
) = take(player.of(NO_BLOCK, look))

private suspend fun <Value> BoundPath<Value>.take(sampled: Sampled<Value>) =
    when (sampled) {
        is Sampled.Found -> fill(sampled.value)
        is Sampled.Missing -> unavailable(sampled.reason)
    }

private val NO_BLOCK = EventReason("no_target_block", "The player looks at no block close enough.")
