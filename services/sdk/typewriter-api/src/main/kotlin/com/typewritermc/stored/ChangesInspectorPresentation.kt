package com.typewritermc.stored

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.literal
import com.typewritermc.presentation.FontWeight
import com.typewritermc.presentation.TextSizing
import com.typewritermc.presentation.TextStyle
import com.typewritermc.presentation.textParagraph
import skirout.editor.v1.presentation.PresentationTextTone

/**
 * Changes are written as a formula, which names what changes. Without one there is nothing to fill in, so the inspector
 * says so instead of showing the address the runtime works with.
 */
object ChangesInspectorPresentation : Authoring {
    val changesView =
        ChangesDefinition.presentation {
            text(
                value = literal("Nothing changes yet. If you have a variable called coins, `coins += 10` adds 10 to it."),
                style = TextStyle(sizing = TextSizing.Exact(literal(12.0)), weight = FontWeight(400), lineHeight = 1.3),
                paragraph = textParagraph(softWrap = true, tone = PresentationTextTone.SECONDARY),
            )
        }
}
