package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.minecraft.player.OwnGameMode
import com.typewritermc.engine.minecraft.player.OwnHotbar
import com.typewritermc.engine.minecraft.player.OwnTime
import com.typewritermc.engine.minecraft.player.OwnWalkSpeed
import com.typewritermc.engine.minecraft.player.OwnWeather
import com.typewritermc.engine.minecraft.player.PlayerPosition
import com.typewritermc.engine.minecraft.player.PlayerRotation
import com.typewritermc.engine.minecraft.player.PlayerTargetBlock
import com.typewritermc.engine.minecraft.player.Weather
import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.events.EveryTick
import com.typewritermc.extensions.basic.events.Health
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Mirror

@Rule
fun Tick<EveryTick>.health(player: PaperPlayerState): Health = Health(player.protagonist, player.health)

@Rule
fun Tick<EveryTick>.ownGameMode(player: PaperPlayerState): OwnGameMode = OwnGameMode(player.protagonist, player.ownGameMode)

@Rule
fun Tick<EveryTick>.position(player: PaperPlayerState): PlayerPosition = Mirror(player.protagonist, player.position)

@Rule
fun Tick<EveryTick>.rotation(player: PaperPlayerState): PlayerRotation = Mirror(player.protagonist, player.rotation)

@Rule
fun Tick<EveryTick>.targetBlock(
    protagonist: Protagonist,
    player: PaperPlayerState,
): PlayerTargetBlock? = player.targetBlock?.let { Mirror(protagonist, it) }

@Rule
fun Tick<EveryTick>.ownWeather(player: PaperPlayerState): OwnWeather =
    OwnWeather(player.protagonist, if (player.raining) Weather.Rain else Weather.Clear)

@Rule
fun Tick<EveryTick>.ownTime(player: PaperPlayerState): OwnTime = OwnTime(player.protagonist, player.worldTime)

@Rule
fun Tick<EveryTick>.ownWalkSpeed(player: PaperPlayerState): OwnWalkSpeed = OwnWalkSpeed(player.protagonist, player.walkSpeed)

@Rule
fun Tick<EveryTick>.ownHotbar(player: PaperPlayerState): OwnHotbar = OwnHotbar(player.protagonist, player.ownHotbar)
