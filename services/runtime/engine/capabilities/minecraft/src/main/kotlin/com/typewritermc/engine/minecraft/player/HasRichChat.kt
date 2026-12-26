package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.events.HasChat

/** A live player whose chat shows rich text. A handler that also runs on other platforms takes a [HasChat]. */
interface HasRichChat : HasChat {
    /** Sends [message] with its colours, clicks and hovers. */
    fun send(message: RichText)
}
