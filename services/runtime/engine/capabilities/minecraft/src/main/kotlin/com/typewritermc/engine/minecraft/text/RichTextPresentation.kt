package com.typewritermc.engine.minecraft.text

import com.typewritermc.discovery.Authoring

/** Shows a rich text in its colours where it is written. */
object RichTextPresentation : Authoring {
    val richTextView = RichTextDefinition.presentation { value { textInput { markup(WRITTEN_LOOKS) } } }
}
