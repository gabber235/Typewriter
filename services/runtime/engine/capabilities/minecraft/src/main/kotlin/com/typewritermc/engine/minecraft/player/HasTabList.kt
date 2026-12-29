package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.events.OfProtagonist

/** A live player whose tab list, the list of players the game shows while a key is held, can have text around it. */
interface HasTabList : OfProtagonist {
    /** Shows [header] above the list and [footer] below it, in place of what was there. Two empty texts give the game's own. */
    suspend fun showTabList(
        header: RichText,
        footer: RichText,
    )
}
