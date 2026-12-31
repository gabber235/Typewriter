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
import com.typewritermc.expression.label
import com.typewritermc.expression.literal
import com.typewritermc.expression.shortcuts.neq
import com.typewritermc.presentation.About
import com.typewritermc.presentation.ContainerStyle
import com.typewritermc.presentation.FontWeight
import com.typewritermc.presentation.IconOptions
import com.typewritermc.presentation.Layout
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
import com.typewritermc.presentation.behindWhite
import com.typewritermc.presentation.event
import com.typewritermc.presentation.everyXRayCard
import com.typewritermc.presentation.happened
import com.typewritermc.presentation.history
import com.typewritermc.presentation.icon
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.literalColor
import com.typewritermc.presentation.now
import com.typewritermc.presentation.number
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
    val title = presentationPart<Element>("card.title")
    val content = presentationPart<Element>("card.content")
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

/** What it is called. */
context(_: CanvasCardScope, _: Layout)
fun title(words: Expr<String, Handled>) = CanvasCard.title { cardTitle(words) }

/** All that lies on its ground, in the middle of it. */
context(_: CanvasCardScope, _: Layout)
fun content(body: Layout.() -> Unit) = CanvasCard.content { cardMiddle(body) }

/** The [icon], and the [title] above the summary. [end] comes behind them. */
fun Layout.cardWords(
    icon: Layout.() -> Unit = { CanvasCard.icon() },
    title: Layout.() -> Unit = { CanvasCard.title() },
    end: (Layout.() -> Unit)? = null,
) = adaptiveLeading {
    gap(Spacing(13.0))
    leading(icon)
    center {
        // It starts at one place on every card, and gives up its summary first when words are large.
        row {
            flexible(fit = FlexFit.TIGHT) {
                column(cross = CrossAxisAlignment.START) {
                    fixed(title)
                    flexible { cardSummary() }
                }
            }
        }
    }
    end?.let { suffix(it) }
}

/** The icon of a resource as its card has it. */
fun Layout.cardIcon() = icon(resourceAppearance().icon, IconOptions(size = 25.0))

/** The summary, unless the title already says it. */
fun Layout.cardSummary() =
    About.summary { words ->
        showIf(words neq resourceAppearance().label) { cardDetail(words) }
    }

/** Words as the title of a card has them. */
fun Layout.cardTitle(words: Expr<String, Handled>) =
    text(
        words,
        TextStyle(weight = FontWeight(650), sizing = TextSizing.Exact(literal(13.0)), lineHeight = 1.25),
        textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
    )

/** Words as the summary on a card has them. */
fun Layout.cardDetail(words: Expr<String, Handled>) =
    text(
        words,
        TextStyle(sizing = TextSizing.Exact(literal(12.0)), lineHeight = 1.3),
        textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
    )

/**
 * The ground of a card in the accent of its resource, with its icon once more large and faint behind [body]. It fills the
 * place it gets.
 */
fun Layout.cardGround(
    outline: PresentationShapeSource? = null,
    body: Layout.() -> Unit,
) {
    val appearance = resourceAppearance()
    val black = literalColor(Color(0xff000000u))
    container(
        ContainerStyle(
            background = appearance.accent.asPresentationColor().behindWhite(),
            foreground = literalColor(Color(0xffffffffu)),
            radius = PresentationRadius.Custom(literal(10.0)),
            shape = outline,
        ),
    ) {
        stack {
            positioned(end = number(-8.0), bottom = number(-16.0)) {
                transform(TransformStyle(rotateZ = number(-0.032))) {
                    icon(appearance.icon, IconOptions(size = 75.0, color = black.withAlpha(0.13)))
                }
            }
            fill(body)
        }
    }
}

/** Puts [body] in the middle of a card, away from its edges. */
fun Layout.cardMiddle(body: Layout.() -> Unit) =
    padding(PresentationInsets(Spacing(10.0), Spacing(5.0), Spacing(12.0), Spacing(5.0))) {
        align(PresentationAlignment.CENTER, body)
    }

/** The card of every element. */
object ElementCard : Authoring {
    val card =
        ElementDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            cardGround(CanvasCard.outline) { CanvasCard.content() }
        }

    val parts =
        ElementDefinition.canvasCard {
            outline(PresentationShape())
            icon { cardIcon() }
            title(appearance.label)
            content { cardWords() }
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
