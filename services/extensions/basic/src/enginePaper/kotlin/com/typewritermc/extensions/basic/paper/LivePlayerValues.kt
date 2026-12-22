package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperProtagonist
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.events.EveryTick
import com.typewritermc.extensions.basic.events.Health
import com.typewritermc.extensions.basic.events.Tick

@Rule
fun Tick<EveryTick>.health(player: PaperProtagonist): Health = Health(player.player.protagonist, player.player.health)
