package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.minecraft.item.PlayerHands
import com.typewritermc.engine.minecraft.item.PlayerInventory
import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.events.EveryTick
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Mirror

@Rule
fun Tick<EveryTick>.inventory(player: PaperPlayerState): PlayerInventory = Mirror(player.protagonist, player.inventory)

@Rule
fun Tick<EveryTick>.hands(
    protagonist: Protagonist,
    player: PaperPlayerState,
): PlayerHands? = player.hands?.let { Mirror(protagonist, it) }
