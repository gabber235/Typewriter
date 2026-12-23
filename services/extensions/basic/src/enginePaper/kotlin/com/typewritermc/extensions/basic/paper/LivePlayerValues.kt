package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.events.EveryTick
import com.typewritermc.extensions.basic.events.Health
import com.typewritermc.extensions.basic.events.Tick

@Rule
fun Tick<EveryTick>.health(player: PaperPlayerState): Health = Health(player.protagonist, player.health)
