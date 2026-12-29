package com.typewritermc.presentation

import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.literal
import com.typewritermc.expression.shortcuts.gt
import com.typewritermc.expression.toText
import com.typewritermc.types.Color
import skirout.editor.v1.presentation.PresentationAlignment
import skirout.editor.v1.presentation.PresentationCurve
import skirout.editor.v1.presentation.PresentationInteractionState.FOCUSED
import skirout.editor.v1.presentation.PresentationInteractionState.HOVERED
import skirout.editor.v1.presentation.PresentationInteractionState.SELECTED
import skirout.editor.v1.presentation.PresentationTextOverflow
import skirout.editor.v1.presentation.PresentationTransitionPolicy

/** Springs into the selected state and eases back out of it: the motion of cards that react to being picked. */
val selectMotion: PresentationTransitionPolicy =
    stateTransition(fallback = transition(DisplayDelay(300), curve = PresentationCurve.EMPHASIZED)) {
        whenAll(SELECTED, transition = transition(DisplayDelay(750), curve = PresentationCurve.ElasticOutWrapper(0.9)))
    }

/** Grows and tilts [body] slightly while it is hovered. */
fun Layout.hoverLift(body: Layout.() -> Unit) =
    transform(
        TransformStyle(
            scale = stateNumber(fallback = 1.0) { whenAll(HOVERED, value = 1.05) },
            rotateZ = stateNumber(fallback = 0.0) { whenAll(HOVERED, value = 0.005) },
            transition = selectMotion,
        ),
        body,
    )

/**
 * Folds [body] up from its bottom edge while a person points at the card or the keyboard is on it, and away again.
 * It waits a moment first, so nothing happens on cards the mouse only passes over.
 */
fun Layout.unfoldWhenPointedAt(body: Layout.() -> Unit) =
    transform(
        TransformStyle(
            origin = PresentationAlignment.BOTTOM_CENTER,
            perspective = 0.003,
            rotateX =
                stateNumber(fallback = FOLDED_BACK) {
                    whenAll(HOVERED, value = 0.0)
                    whenAll(FOCUSED, value = 0.0)
                },
            transition =
                stateTransition(fallback = transition(DisplayDelay(140), curve = PresentationCurve.EASE_OUT)) {
                    whenAll(HOVERED, transition = unfolding)
                    whenAll(FOCUSED, transition = unfolding)
                },
        ),
        body,
    )

/** Folded back so far that only its edge is left. It stays within its own room on the way. */
private const val FOLDED_BACK = -0.25

private val unfolding = transition(DisplayDelay(320), curve = PresentationCurve.EMPHASIZED, after = DisplayDelay(160))

/** A strip of paper with a short [label], and [color] at its start, such as the name that belongs to a [cardRibbon]. */
fun Layout.paperLabel(
    label: Expr<String, Handled>,
    color: PresentationColor,
) = container(ContainerStyle(background = LABEL_PAPER, foreground = LABEL_PAPER.monochromeOn(), radius = LABEL_RADIUS)) {
    stack {
        positioned(top = number(0.0), start = number(0.0), bottom = number(0.0), width = number(6.0)) {
            container(ContainerStyle(background = color, radius = LABEL_RADIUS)) {}
        }
        padding(PresentationInsets(Spacing(11.0), Spacing(2.0), Spacing(6.0), Spacing(2.0))) {
            text(
                value = label,
                style = TextStyle(sizing = TextSizing.Exact(literal(12.0)), weight = FontWeight(600), lineHeight = 1.15),
                paragraph = textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
            )
        }
    }
}

private val LABEL_RADIUS = PresentationRadius.Custom(literal(2.0))
private val LABEL_PAPER = brightnessColor(light = literalColor(Color(0xfffbf7ecu)), dark = literalColor(Color(0xffd9d3c5u)))

/**
 * A standing volume of [width] by [height] logical pixels: a cover in [accent] with a hinge, paper pages and a back
 * cover. On selection the cover tilts open and the pages fan out. [cover] fills the cover inside its margins, and
 * [ribbons] hang out of the pages at the bottom, so any resource type can stand as a volume.
 */
fun Layout.stackedCard(
    accent: PresentationColor,
    width: Double,
    height: Double,
    ribbons: (Layout.() -> Unit)? = null,
    cover: Layout.() -> Unit,
) {
    size(width = width, height = height) {
        stack {
            backCover(accent)
            if (ribbons != null) {
                positioned(start = number(26.0), bottom = number(0.0), height = number(RIBBON_ROOM + 20.0), body = ribbons)
            }
            PAGES.forEach { page -> page(page) }
            positioned(top = number(0.0), start = number(0.0), end = number(0.0), bottom = number(RIBBON_ROOM)) {
                transform(
                    TransformStyle(
                        origin = PresentationAlignment.CENTER_START,
                        perspective = 0.002,
                        rotateY = stateNumber(fallback = 0.0) { whenAll(SELECTED, value = 0.05) },
                        scale = stateNumber(fallback = 1.0) { whenAll(SELECTED, value = 0.9) },
                        transition = selectMotion,
                    ),
                ) {
                    cardCover(accent, cover)
                }
            }
        }
    }
}

/** One ribbon that hangs out of a [stackedCard] in [color]. */
fun Layout.cardRibbon(color: PresentationColor) =
    container(ContainerStyle(background = color, radius = PresentationRadius.Custom(literal(2.0)))) {
        size(width = 10.0, height = RIBBON_ROOM + 20.0) {}
    }

/** A small number in a corner of a card, such as how much is in it. Nothing for an empty one. */
fun Layout.cardCount(count: Expr<Int, Handled>) =
    showIf(count gt 0) {
        text(
            count.toText(),
            style = TextStyle(sizing = TextSizing.Exact(literal(13.0)), weight = FontWeight(600), lineHeight = 1.0),
        )
    }

/** How far ribbons reach out below the pages. */
private const val RIBBON_ROOM = 14.0

/** One page behind the cover. Insets are logical pixels at rest and when selected. */
private data class PageLayer(
    val edge: Double,
    val raisedEdge: Double,
    val end: Double,
    val raisedEnd: Double,
    val light: Color,
    val dark: Color,
)

private val PAGES =
    listOf(
        PageLayer(edge = 5.0, raisedEdge = 12.0, end = 3.0, raisedEnd = 4.0, light = Color(0xffcfc8b8u), dark = Color(0xff9d978bu)),
        PageLayer(edge = 5.0, raisedEdge = 10.0, end = 5.0, raisedEnd = 9.0, light = Color(0xfff6f1e4u), dark = Color(0xffcdc7b9u)),
        PageLayer(edge = 5.0, raisedEdge = 9.0, end = 7.0, raisedEnd = 11.0, light = Color(0xffddd6c6u), dark = Color(0xffaea89bu)),
        PageLayer(edge = 5.0, raisedEdge = 7.0, end = 8.0, raisedEnd = 15.0, light = Color(0xfffbf7ecu), dark = Color(0xffd9d3c5u)),
    )

private fun StackLayout.backCover(accent: PresentationColor) {
    val edge = stateNumber(fallback = 0.0) { whenAll(SELECTED, value = 10.0) }
    positioned(
        top = edge,
        bottom = stateNumber(fallback = RIBBON_ROOM) { whenAll(SELECTED, value = RIBBON_ROOM + 10.0) },
        start = number(4.0),
        end = number(0.0),
        transition = selectMotion,
    ) {
        container(
            ContainerStyle(
                radius = COVER_RADIUS,
                background =
                    brightnessColor(
                        light = accent.adjusted(lightness = -0.12, chroma = -0.05),
                        dark = accent.adjusted(lightness = -0.16, chroma = -0.1),
                    ),
            ),
        ) {}
    }
}

private fun StackLayout.page(layer: PageLayer) {
    positioned(
        top = stateNumber(fallback = layer.edge) { whenAll(SELECTED, value = layer.raisedEdge) },
        bottom =
            stateNumber(fallback = RIBBON_ROOM + layer.edge) { whenAll(SELECTED, value = RIBBON_ROOM + layer.raisedEdge) },
        end = stateNumber(fallback = layer.end) { whenAll(SELECTED, value = layer.raisedEnd) },
        start = number(6.0),
        transition = selectMotion,
    ) {
        container(
            ContainerStyle(
                radius = PresentationRadius.Custom(literal(3.0)),
                background = brightnessColor(light = literalColor(layer.light), dark = literalColor(layer.dark)),
            ),
        ) {}
    }
}

private val COVER_RADIUS = PresentationRadius.Custom(literal(8.0))

/** The accent cover with the groove it folds along; [content] sits inside its margins. */
private fun Layout.cardCover(
    accent: PresentationColor,
    content: Layout.() -> Unit,
) {
    stack {
        positioned(top = number(0.0), start = number(0.0), bottom = number(0.0), end = number(10.0)) {
            container(ContainerStyle(background = accent, foreground = accent.monochromeOn(), radius = COVER_RADIUS)) {
                padding(
                    PresentationInsets(start = Spacing(21.0), top = Spacing(12.0), end = Spacing(9.0), bottom = Spacing(12.0)),
                    content,
                )
            }
        }
        // Light falls from the start, so the near side of the groove is dark and the far side catches it.
        groove(at = 11.0, width = 2.0, color = accent.adjusted(lightness = -0.1))
        groove(at = 13.0, width = 1.0, color = accent.adjusted(lightness = 0.08))
    }
}

private fun StackLayout.groove(
    at: Double,
    width: Double,
    color: PresentationColor,
) = positioned(top = number(0.0), start = number(at), bottom = number(0.0), width = number(width)) {
    container(ContainerStyle(background = color)) {}
}
