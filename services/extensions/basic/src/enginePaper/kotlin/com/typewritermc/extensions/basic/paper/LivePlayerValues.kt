package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.events.EveryTick
import com.typewritermc.extensions.basic.events.GameMode
import com.typewritermc.extensions.basic.events.Health
import com.typewritermc.extensions.basic.events.PlayerGameMode
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.live.Mirror
import org.bukkit.GameMode as PaperGameMode

@Rule
fun Tick<EveryTick>.health(player: PaperPlayerState): Health = Health(player.protagonist, player.health)

@Rule
fun Tick<EveryTick>.gameMode(player: PaperPlayerState): PlayerGameMode =
    Mirror(
        player.protagonist,
        when (player.gameMode) {
            PaperGameMode.SURVIVAL -> GameMode.Survival
            PaperGameMode.CREATIVE -> GameMode.Creative
            PaperGameMode.ADVENTURE -> GameMode.Adventure
            PaperGameMode.SPECTATOR -> GameMode.Spectator
        },
    )
