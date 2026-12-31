package com.typewritermc.extensions.conformance

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.CanvasCard
import com.typewritermc.elements.canvasCard
import com.typewritermc.elements.cardDetail
import com.typewritermc.elements.cardWords
import com.typewritermc.elements.content
import com.typewritermc.elements.outline
import com.typewritermc.expression.conditional
import com.typewritermc.expression.literal
import com.typewritermc.expression.shortcuts.plus
import com.typewritermc.expression.toText
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.PresentationShape
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.XRay
import com.typewritermc.presentation.about
import com.typewritermc.presentation.aboutValue
import com.typewritermc.presentation.card
import com.typewritermc.presentation.edge
import com.typewritermc.presentation.failed
import com.typewritermc.presentation.happened
import com.typewritermc.presentation.history
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.noSummary
import com.typewritermc.presentation.nothing
import com.typewritermc.presentation.now
import com.typewritermc.presentation.player
import com.typewritermc.presentation.presentationPart
import com.typewritermc.presentation.summary
import com.typewritermc.presentation.xray
import com.typewritermc.presentation.xrayCard
import com.typewritermc.presentation.xrayRow
import com.typewritermc.presentation.xrayWords
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.presentation.CrossAxisAlignment
import skirout.editor.v1.presentation.FlexFit

/** A ticket: a hole in its edge where its stub tears off. */
val punched =
    edge {
        straight(43.0)
        bite(radius = 7.0)
        straight()
    }

/** Something that sells. The card of every shop is a ticket with a sign on it. */
interface ShopEntry : ConformanceEntry

/** What this extension came up with itself, which other extensions can change and read like what the SDK has. */
object Shops {
    /** What hangs at the end of the card of a shop. */
    val sign = presentationPart<ShopEntry>("shop.sign")

    /** What the till says about it on the card that a person gets by pointing at a shop in the X-ray. */
    val till = presentationPart<ShopEntry>("shop.till")

    /** How many days what it sells stays good. */
    val fresh = aboutValue<ShopEntry, Int>("shop.fresh")
}

object ShopCard : Authoring {
    val card =
        ShopEntryDefinition.canvasCard {
            outline(PresentationShape(top = punched, bottom = punched))
            content { cardWords(end = { Shops.sign() }) }
            Shops.sign { cardDetail(literal("Open")) }
        }
}

/** What a shop is to a player in the X-ray. A bakery says only one part of it in another way. */
object ShopXRay : Authoring {
    val xray =
        ShopEntryDefinition.xray {
            now(player + " is shopping")
            happened(conditional(failed, literal("No sale"), literal("Sold something")))
            card { xrayCard(more = { Shops.till() }) }
            Shops.till { xrayRow { xrayWords(literal("Pay at the till")) } }
        }

    val bakery =
        BakeryEntryDefinition.xray {
            happened(expressions.price.toText() + " coins for bread")
            Shops.till { xrayRow { xrayWords(literal("The till takes ") + expressions.price.toText() + " coins") } }
        }

    val stall = StallEntryDefinition.xray { XRay.happened.nothing() }

    /** Coming and going are one visit, so only the last of the two is remembered. */
    val fish = FishStallEntryDefinition.xray { history(literal("visit")) }
}

/** A shop that leaves its summary out, so its card only has a name. */
@TypewriterType(id = "019d3a87000370008000000000000003")
@TypewriterDisplay(name = "Market Stall", description = "Sells what is in season", icon = "material-symbols:storefront", color = "#00897B")
data class StallEntry(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
) : ShopEntry

object StallAbout : Authoring {
    val about = StallEntryDefinition.about { noSummary() }
}

/** A shop that only tells what matters about it, and says nothing about its card. */
@TypewriterType(id = "019d3a87000470008000000000000004")
@TypewriterDisplay(name = "Bakery", description = "Sells bread", icon = "mdi:gift", color = "#F57C00")
data class BakeryEntry(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
    val price: Int = 3,
) : ShopEntry

object BakeryAbout : Authoring {
    val about = BakeryEntryDefinition.about { summary(expressions.price.toText() + " coins") }
}

/** A shop that says nothing about itself. Its card is the ticket of every shop, and its summary the kind it is. */
@TypewriterType(id = "019d3a87000770008000000000000007")
@TypewriterDisplay(name = "Boat Rental", description = "Lends boats", icon = "material-symbols:sailing", color = "#00838F")
data class BoatRentalEntry(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
) : ShopEntry

/** A shop that only changes the sign, with something it tells about itself. */
@TypewriterType(id = "019d3a87000670008000000000000006")
@TypewriterDisplay(name = "Fish Stall", description = "Sells what was caught", icon = "mdi:fish", color = "#0277BD")
data class FishStallEntry(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
    val catch: String = "Cod and herring",
    val daysFresh: Int = 2,
) : ShopEntry

object FishStallCard : Authoring {
    val about =
        FishStallEntryDefinition.about {
            summary(expressions.catch)
            Shops.fresh(expressions.daysFresh)
        }

    val card =
        FishStallEntryDefinition.canvasCard {
            Shops.sign { Shops.fresh { days -> cardDetail(days.toText() + " days") } }
        }
}

/** An entry that puts what is on its card together itself. It still lies on the ground of a card, in the middle of it. */
@TypewriterType(id = "019d3a87000570008000000000000005")
@TypewriterDisplay(name = "Sign Post", description = "Shows the way", icon = "material-symbols:map", color = "#5E35B1")
data class SignPostEntry(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
) : ConformanceEntry

/** The board of a sign post, which points where the way goes on. */
val pointing =
    edge {
        straight()
        slant(depth = 15.0, length = 24.0)
    }

object SignPostCard : Authoring {
    val about = SignPostEntryDefinition.about { summary("Shows the way") }

    val card =
        SignPostEntryDefinition.canvasCard {
            outline(PresentationShape(top = pointing, bottom = pointing))
            content {
                row(spacing = Spacing(12.5)) {
                    fixed { CanvasCard.icon() }
                    flexible(fit = FlexFit.TIGHT) { CanvasCard.label() }
                }
            }
        }
}
