package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.player.CanBeLocked
import com.typewritermc.engine.minecraft.player.GameMode
import com.typewritermc.engine.minecraft.player.HasGameMode
import com.typewritermc.engine.minecraft.player.PlayedGameMode
import com.typewritermc.engine.minecraft.player.PlayerLocked
import com.typewritermc.events.Rule
import com.typewritermc.live.Shown
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed

// Gives a player the game mode overrides make of theirs, and keeps them in place while an override says so.

@Rule
suspend fun Added<Shown<PlayedGameMode, GameMode>>.play(player: HasGameMode) = player.playAs(value.value)

@Rule
suspend fun Changed<Shown<PlayedGameMode, GameMode>>.play(player: HasGameMode) = player.playAs(new.value)

@Rule
suspend fun Removed<Shown<PlayedGameMode, GameMode>>.play(player: HasGameMode) = player.playAs(null)

@Rule
suspend fun Added<Shown<PlayerLocked, Boolean>>.lock(player: CanBeLocked) = player.lock(value.value)

@Rule
suspend fun Changed<Shown<PlayerLocked, Boolean>>.lock(player: CanBeLocked) = player.lock(new.value)

@Rule
suspend fun Removed<Shown<PlayerLocked, Boolean>>.lock(player: CanBeLocked) = player.lock(false)

/** Whoever died can walk again, since the game gives them a new body. */
@Rule
suspend fun PlayerRespawn.lockAgain(
    shown: Shown<PlayerLocked, Boolean>,
    player: CanBeLocked,
) = player.lock(shown.value)
