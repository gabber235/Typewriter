package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.player.HasOwnWorld
import com.typewritermc.engine.minecraft.player.OwnWalkSpeed
import com.typewritermc.engine.minecraft.player.PlayerTime
import com.typewritermc.engine.minecraft.player.PlayerWalkSpeed
import com.typewritermc.engine.minecraft.player.PlayerWeather
import com.typewritermc.engine.minecraft.player.Weather
import com.typewritermc.events.Rule
import com.typewritermc.live.Shown
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed

// Makes a player see and feel what overrides make of the things of the game.

@Rule
suspend fun Added<Shown<PlayerWeather, Weather>>.weather(player: HasOwnWorld) = player.showWeather(value.value)

@Rule
suspend fun Changed<Shown<PlayerWeather, Weather>>.weather(player: HasOwnWorld) = player.showWeather(new.value)

@Rule
suspend fun Removed<Shown<PlayerWeather, Weather>>.weather(player: HasOwnWorld) = player.showWeather(null)

@Rule
suspend fun Added<Shown<PlayerTime, Int>>.time(player: HasOwnWorld) = player.showTime(value.value)

@Rule
suspend fun Changed<Shown<PlayerTime, Int>>.time(player: HasOwnWorld) = player.showTime(new.value)

@Rule
suspend fun Removed<Shown<PlayerTime, Int>>.time(player: HasOwnWorld) = player.showTime(null)

@Rule
suspend fun Added<Shown<PlayerWalkSpeed, Double>>.walkSpeed(player: HasOwnWorld) = player.walkAt(value.value)

@Rule
suspend fun Changed<Shown<PlayerWalkSpeed, Double>>.walkSpeed(player: HasOwnWorld) = player.walkAt(new.value)

@Rule
suspend fun Removed<Shown<PlayerWalkSpeed, Double>>.walkSpeed(player: HasOwnWorld) = player.walkAt(null)

/** What the player is shown is set against their own speed, so that is done again when something else changes theirs. */
@Rule
suspend fun Changed<OwnWalkSpeed>.keep(
    shown: Shown<PlayerWalkSpeed, Double>,
    player: HasOwnWorld,
) = player.walkAt(shown.value)

/** Whoever died walks at their own speed, since the game gives them a new body. */
@Rule
suspend fun PlayerRespawn.keep(
    shown: Shown<PlayerWalkSpeed, Double>,
    player: HasOwnWorld,
) = player.walkAt(shown.value)
