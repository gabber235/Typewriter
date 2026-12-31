@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.expression.causes
import com.typewritermc.expression.happened
import com.typewritermc.expression.known
import com.typewritermc.expression.literal
import com.typewritermc.expression.name
import com.typewritermc.expression.now
import com.typewritermc.expression.others
import com.typewritermc.expression.shortcuts.neq
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.`when`
import com.typewritermc.expression.words
import com.typewritermc.types.Resource
import skirout.editor.v1.presentation.CrossAxisAlignment
import skirout.editor.v1.presentation.PresentationTextTone

/**
 * The parts of the card that a person gets by pointing at something in the X-ray. A type says what they are inside
 * [xray]. The panel adds the ground it lies on, what is wrong with the resource, and the buttons.
 */
object XRayCard {
    /** All that is on it. */
    val content = presentationPart<Resource>("xray.card")

    /** What it is called. */
    val title = presentationPart<Resource>("xray.card.title")

    /** What it is to the player now, with [XRay.now] or [XRay.otherwise]. */
    val now = presentationPart<Resource>("xray.card.now")

    /** The last thing it did, with [XRay.happened]. */
    val happened = presentationPart<Resource>("xray.card.happened")

    /** The values it was given. */
    val gave = presentationPart<Resource>("xray.card.gave")

    /** The older histories. */
    val others = presentationPart<Resource>("xray.card.others")
}

/** All that is on the card that a person gets by pointing at it. */
context(_: XRayScope, _: Layout)
fun card(body: Layout.() -> Unit) = XRayCard.content(body)

/** Every part of the card, one below the other. [more] comes below what happened. */
fun Layout.xrayCard(more: Layout.() -> Unit = {}) =
    column(cross = CrossAxisAlignment.START) {
        XRayCard.title()
        XRayCard.now()
        XRayCard.happened()
        more()
        XRayCard.gave()
        XRayCard.others()
    }

/** A row of the card, away from the one above it. */
fun Layout.xrayRow(body: Layout.() -> Unit) = padding(PresentationInsets(Spacing.NONE, Spacing(8.0), Spacing.NONE, Spacing.NONE), body)

/** Words as the card has them, or nothing where they are missing. [quiet] ones only add to the others. */
fun Layout.xrayWords(
    words: Expr<String, MissingPolicy>,
    quiet: Boolean = false,
) = text(
    words.orIfBlank(""),
    TextStyle(sizing = TextSizing.Exact(literal(if (quiet) 12.0 else 14.0)), lineHeight = 1.4),
    textParagraph(softWrap = true, tone = if (quiet) PresentationTextTone.SECONDARY else PresentationTextTone.PRIMARY),
)

/** What every card has in its parts, unless a type says something else. */
context(_: XRayScope, layout: Layout)
fun everyXRayCard() =
    with(DefaultXRayCard) {
        card { xrayCard() }
        XRayCard.title { title() }
        XRayCard.now { now() }
        XRayCard.happened { happened() }
        XRayCard.gave { gave() }
        XRayCard.others { others() }
    }

private object DefaultXRayCard {
    fun Layout.title() =
        text(
            xrayStory().name,
            TextStyle(weight = FontWeight(600), sizing = TextSizing.Exact(literal(14.0)), lineHeight = 1.4),
            textParagraph(softWrap = true),
        )

    fun Layout.now() {
        val now = xrayStory().now
        showIf(now.known) { fact("xray.sign.now", now.`when`, now.words) }
    }

    fun Layout.happened() {
        val happened = xrayStory().happened
        showIf(happened.known) {
            fact("xray.sign.happened", happened.`when`, happened.words) {
                repeated<String, String>(happened.causes) { xrayWords(item, quiet = true) }
            }
        }
    }

    /** The panel draws them, as it does everywhere a formula is explained. */
    fun Layout.gave() = slot("xray.gave")

    fun Layout.others() = repeated<String, String>(xrayStory().others) { xrayRow { xrayWords(item, quiet = true) } }

    /** The panel draws the sign, since what a light means is the same for everything. */
    private fun Layout.fact(
        sign: String,
        since: Expr<String, Handled>,
        words: Expr<String, Handled>,
        between: Layout.() -> Unit = {},
    ) = xrayRow {
        column(cross = CrossAxisAlignment.START) {
            row {
                slot(sign)
                flexible {
                    text(
                        since,
                        TextStyle(weight = FontWeight(600), sizing = TextSizing.Exact(literal(14.0)), lineHeight = 1.4),
                        textParagraph(softWrap = true),
                    )
                }
            }
            between()
            showIf(words neq literal("")) { xrayWords(words) }
        }
    }
}
