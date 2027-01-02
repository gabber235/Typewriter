@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.elements

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.Authoring
import com.typewritermc.discovery.AuthoringType
import com.typewritermc.discovery.ViewBlock
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.accent
import com.typewritermc.expression.icon
import com.typewritermc.expression.kind
import com.typewritermc.expression.literal
import com.typewritermc.expression.name
import com.typewritermc.expression.shortcuts.neq
import com.typewritermc.presentation.About
import com.typewritermc.presentation.ContainerStyle
import com.typewritermc.presentation.FontWeight
import com.typewritermc.presentation.IconOptions
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.PresentationColor
import com.typewritermc.presentation.PresentationInsets
import com.typewritermc.presentation.PresentationRadius
import com.typewritermc.presentation.PresentationShape
import com.typewritermc.presentation.PresentationShapeSource
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.TextSizing
import com.typewritermc.presentation.TextStyle
import com.typewritermc.presentation.TransformStyle
import com.typewritermc.presentation.XRayCard
import com.typewritermc.presentation.about
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.event
import com.typewritermc.presentation.everyXRayCard
import com.typewritermc.presentation.happened
import com.typewritermc.presentation.history
import com.typewritermc.presentation.icon
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.literalColor
import com.typewritermc.presentation.now
import com.typewritermc.presentation.number
import com.typewritermc.presentation.on
import com.typewritermc.presentation.otherwise
import com.typewritermc.presentation.outcome
import com.typewritermc.presentation.presentationPart
import com.typewritermc.presentation.presentationShape
import com.typewritermc.presentation.summary
import com.typewritermc.presentation.textParagraph
import com.typewritermc.presentation.withAlpha
import com.typewritermc.presentation.xray
import com.typewritermc.types.Color
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.CrossAxisAlignment
import skirout.editor.v1.presentation.FlexFit
import skirout.editor.v1.presentation.PresentationAlignment
import skirout.editor.v1.presentation.PresentationTextOverflow

/** The parts of the card an element has on the canvas of a page. A type says what they are inside [canvasCard]. */
object CanvasCard {
    val outline = presentationShape<Element>("card.outline")
    val icon = presentationPart<Element>("card.icon")
    val label = presentationPart<Element>("card.label")
    val content = presentationPart<Element>("card.content")
    val entering = presentationPart<Element>("card.entering")
    val leaving = presentationPart<Element>("card.leaving")
}

/** The place where a type says how its card differs. Only [canvasCard] makes one. */
class CanvasCardScope internal constructor()

/**
 * Says what differs on the card of this type and every type below it. All else comes from the nearest type above that
 * says it, and what a card tells comes from [com.typewritermc.presentation.about].
 *
 * A card always has the ground of its accent, which fills its place on the page. The page adds the shadow it lies on,
 * its state and the sign of a problem, all around its outline.
 *
 * ```kotlin
 * object ShopCard : Authoring {
 *     val card = ShopEntryDefinition.canvasCard { outline(PresentationShape(top = ticket, bottom = ticket)) }
 * }
 * ```
 */
fun <P : Layout> AuthoringType<*, P>.canvasCard(body: context(CanvasCardScope) P.() -> Unit): ViewBlock =
    parts(PresentationRole.ITEM) { body(CanvasCardScope(), this) }

/** What its top and bottom look like. Its left and right end tell what the lines on a page say about it. */
context(_: CanvasCardScope, _: Layout)
fun outline(shape: PresentationShape) = CanvasCard.outline(shape)

/** What its kind looks like, in front of its words. */
context(_: CanvasCardScope, _: Layout)
fun icon(body: Layout.() -> Unit) = CanvasCard.icon(body)

/** What it is called, above its summary. */
context(_: CanvasCardScope, _: Layout)
fun title(words: Expr<String, Handled>) = CanvasCard.label { resourceLabel(words) }

/** All that lies on its ground, in the middle of it. */
context(_: CanvasCardScope, _: Layout)
fun content(body: Layout.() -> Unit) = CanvasCard.content(body)

/** What stands on the line that comes in, just outside the card. It is nothing for most, so one that is there stands out. */
context(_: CanvasCardScope, _: Layout)
fun entering(body: Layout.() -> Unit) = CanvasCard.entering(body)

/** What stands on the line that goes out, just outside the card. */
context(_: CanvasCardScope, _: Layout)
fun leaving(body: Layout.() -> Unit) = CanvasCard.leaving(body)

/** A small sign beside a card, which says [meaning] to who points at it. */
fun Layout.cardSign(
    icon: String,
    meaning: String,
    color: PresentationColor,
) = tooltip(literal(meaning)) {
    container(ContainerStyle(background = color, foreground = color.on(), radius = PresentationRadius.Custom(literal(SIGN / 2)))) {
        size(width = SIGN, height = SIGN) {
            align(PresentationAlignment.CENTER) { icon(literal(icon), IconOptions(size = 10.0, color = color.on())) }
        }
    }
}

/** How large a [cardSign] is. */
private const val SIGN = 14.0

/** How far a [cardSign] stands from its card. */
private const val SIGN_AWAY = 2.0

/** The [icon], and the [label] beside it. [end] comes behind them, and is the first to go where there is little room. */
fun Layout.cardWords(
    icon: Layout.() -> Unit = { CanvasCard.icon() },
    label: Layout.() -> Unit = { CanvasCard.label() },
    end: (Layout.() -> Unit)? = null,
) = adaptiveLeading {
    gap(Spacing(12.5))
    leading(icon)
    center(label)
    end?.let { suffix(it) }
}

/** Words as the summary on a card has them. */
fun Layout.cardDetail(words: Expr<String, Handled>) =
    text(
        words,
        TextStyle(sizing = TextSizing.Exact(literal(12.0)), lineHeight = 1.3),
        textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
    )

/** The card of every element. */
object ElementCard : Authoring {
    val card =
        ElementDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            stack {
                resourceGround(CanvasCard.outline) { CanvasCard.content() }
                positioned(top = number(0.0), bottom = number(0.0), start = number(-SIGN - SIGN_AWAY)) {
                    align(PresentationAlignment.CENTER) { CanvasCard.entering() }
                }
                positioned(top = number(0.0), bottom = number(0.0), end = number(-SIGN - SIGN_AWAY)) {
                    align(PresentationAlignment.CENTER) { CanvasCard.leaving() }
                }
            }
        }

    val parts =
        ElementDefinition.canvasCard {
            outline(PresentationShape())
            icon { resourceMark() }
            title(appearance.name)
            content { cardWords() }
            entering {}
            leaving {}
        }
}

/** The end of the chain: what tells nothing about itself still has a kind. */
object AboutElements : Authoring {
    val about = ElementDefinition.about { summary(appearance.kind) }
}

/** What the game tells is enough for most entries, and every event has a history of its own. */
object ElementXRay : Authoring {
    val card = ElementDefinition.presentation(roles = setOf(PresentationRole.XRAY)) { XRayCard.content() }

    val xray =
        ElementDefinition.xray {
            now(outcome)
            otherwise(outcome)
            happened(outcome)
            history(event)
            everyXRayCard()
        }
}

object AboutCues : Authoring {
    val about = CueDefinition.about { summary(appearance.kind) }
}
