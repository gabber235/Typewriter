package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperPlayerState
import com.typewritermc.events.Rule
import com.typewritermc.events.fill
import com.typewritermc.extensions.basic.events.UsePlayerName

@Rule
suspend fun UsePlayerName.answer(player: PaperPlayerState) = into.fill(player.name)
