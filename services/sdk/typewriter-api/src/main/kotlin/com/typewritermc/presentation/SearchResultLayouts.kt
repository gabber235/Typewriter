package com.typewritermc.presentation

import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.literal
import skirout.editor.v1.presentation.PresentationTextOverflow
import skirout.editor.v1.presentation.PresentationTextTone

fun Layout.searchTitle(value: Expr<String, Handled>) {
    text(
        value = value,
        style = TextStyle(sizing = TextSizing.Exact(literal(14.0)), weight = FontWeight(500), lineHeight = 1.1),
        paragraph =
            textParagraph(
                maxLines = 1,
                overflow = PresentationTextOverflow.ELLIPSIS,
            ),
    )
}

fun Layout.searchDescription(value: Expr<String, Handled>) {
    text(
        value = value,
        style = TextStyle(sizing = TextSizing.Exact(literal(12.0)), weight = FontWeight(400), lineHeight = 1.2),
        paragraph =
            textParagraph(
                maxLines = 1,
                overflow = PresentationTextOverflow.ELLIPSIS,
                tone = PresentationTextTone.SECONDARY,
            ),
    )
}

/**
 * A tag in the details of a search row: a light tint of [accent] on the row, with text that stays readable on that tint.
 * The row itself shows focus and selection.
 */
fun Layout.searchChip(
    label: Expr<String, Handled>,
    accent: PresentationColor,
) {
    val background = accent.withAlpha(0.30).over(ambientBackground())
    container(
        ContainerStyle(
            background = background,
            foreground = background.on(),
            radius = PresentationRadius.Custom(literal(1000.0)),
            transition = stateTransition(transition(DisplayDelay(300))),
        ),
    ) {
        padding(PresentationInsets(Spacing(7.0), Spacing(3.0), Spacing(7.0), Spacing(3.0))) {
            text(
                value = label,
                style = TextStyle(sizing = TextSizing.Exact(literal(12.0)), weight = FontWeight(400)),
                paragraph = textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
            )
        }
    }
}
