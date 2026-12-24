package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.events.EveryTick
import com.typewritermc.extensions.basic.events.OnlinePlayer
import com.typewritermc.extensions.basic.events.Tick

@Rule
fun Tick<EveryTick>.online(player: PaperPlayerState): OnlinePlayer = OnlinePlayer(player.session, player.name)
