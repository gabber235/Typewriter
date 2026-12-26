package com.typewritermc.presentation

import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterType

/** Text in runs of one style each. A computation gives it to a [computedText][PresentationContent.computedText]. */
@TypewriterType(id = STYLED_TEXT_TYPE_ID)
data class StyledText(
    val runs: List<StyledTextRun>,
)

/**
 * One stretch of text. Without a [color] it has the colour of the text around it. A [placeholder] only names what stands
 * there, such as a translation the player's own game writes.
 */
@TypewriterType(id = "4cf59eb97d544cdfbb4f968ec42f676b")
data class StyledTextRun(
    val text: String,
    val color: Color? = null,
    val bold: Boolean = false,
    val italic: Boolean = false,
    val underlined: Boolean = false,
    val strikethrough: Boolean = false,
    val obfuscated: Boolean = false,
    val placeholder: Boolean = false,
)

const val STYLED_TEXT_TYPE_ID = "6f56d39e860a4d819f4b8e5ea641bddf"
