package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.player.HasHotbar
import com.typewritermc.engine.minecraft.player.PlayerHotbar
import com.typewritermc.events.Rule
import com.typewritermc.live.Shown
import com.typewritermc.live.ShownByKey
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed

// Puts the items overrides say in the hotbar of a player.

@Rule
suspend fun Added<Shown<PlayerHotbar, ShownByKey>>.lend(player: HasHotbar) = player.lendHotbar(value.value.items)

@Rule
suspend fun Changed<Shown<PlayerHotbar, ShownByKey>>.lend(player: HasHotbar) = player.lendHotbar(new.value.items)

@Rule
suspend fun Removed<Shown<PlayerHotbar, ShownByKey>>.lend(player: HasHotbar) = player.lendHotbar(emptyMap())

/** The items by slot. A slot an override leaves without one keeps the player's own. */
private val ShownByKey.items: Map<Int, Item>
    get() = values.entries.mapNotNull { (slot, item) -> (item as Item?)?.let { slot as Int to it } }.toMap()

/** The game empties a hotbar when its player dies. */
@Rule
suspend fun PlayerRespawn.lendAgain(
    shown: Shown<PlayerHotbar, ShownByKey>,
    player: HasHotbar,
) = player.lendHotbar(shown.value.items)
