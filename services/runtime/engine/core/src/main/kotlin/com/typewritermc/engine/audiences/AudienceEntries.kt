package com.typewritermc.engine.audiences

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.canvasCard
import com.typewritermc.elements.outline
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.pages.ChainEntry
import com.typewritermc.engine.pages.ManifestEntry
import com.typewritermc.engine.pages.ManifestPage
import com.typewritermc.events.PlayerContext
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.plus
import com.typewritermc.expression.size
import com.typewritermc.expression.toText
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.live.DecidesLive
import com.typewritermc.live.LiveNeeds
import com.typewritermc.presentation.PresentationEdgeLength.Share
import com.typewritermc.presentation.PresentationShape
import com.typewritermc.presentation.about
import com.typewritermc.presentation.edge
import com.typewritermc.presentation.formulaSource
import com.typewritermc.presentation.now
import com.typewritermc.presentation.otherwise
import com.typewritermc.presentation.outcome
import com.typewritermc.presentation.summary
import com.typewritermc.presentation.xray
import com.typewritermc.types.Many
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.time.Instant

/** What the criterion of an audience reads: the protagonist it is asked about, this engine and who can take a place. */
interface AudienceContext : PlayerContext {
    /**
     * Who can take a place: at a root everyone in the game its book applies to, by when they came, and below it who is
     * in one of its parents, by when they entered it. A panel user takes no place.
     */
    val considered: List<AudienceMember>
}

/** [protagonist] has a place [since] then. [here] says whether this engine holds their session. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a06")
data class AudienceMember(
    val protagonist: Protagonist,
    val since: Instant,
    val here: Boolean,
)

/** An entry that can hang under an audience, and then only counts for who is inside. */
interface AudienceChild : ManifestEntry

/**
 * A node of an audience tree. A protagonist is inside it only while inside one of the entries naming it as a child; an
 * entry nothing names is a root, and considers every protagonist its book applies to.
 */
interface AudienceEntry : AudienceChild {
    val children: Set<Ref<AudienceTree.Parent, AudienceChild>>
}

/** Holds the protagonists its parents hold for whom [criterion] is true. A criterion without a value holds nobody. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a01")
@TypewriterDisplay(
    name = "Formula Audience",
    description = "Includes players who meet the condition in your formula.",
    icon = "mdi:account-filter",
    color = "#4CAF50",
)
data class FormulaAudienceEntry(
    override val page: Ref<PageElements.Element, ManifestPage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val children: Set<Ref<AudienceTree.Parent, AudienceChild>> = emptySet(),
    val criterion: Var<Boolean, AudienceContext>,
) : AudienceEntry,
    DecidesLive

/**
 * Starts links when a protagonist enters or leaves its parents. Joining counts as entering while [fireOnJoin] is set;
 * quitting or moving away never counts as leaving.
 */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a02")
@TypewriterDisplay(
    name = "Trigger Audience",
    description = "Follows links when a player joins or leaves the audience above this entry.",
    icon = "mdi:account-arrow-right",
    color = "#4CAF50",
)
data class TriggerAudienceEntry(
    override val page: Ref<PageElements.Element, ManifestPage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val children: Set<Ref<AudienceTree.Parent, AudienceChild>> = emptySet(),
    val onEnter: List<Link> = emptyList(),
    val onExit: List<Link> = emptyList(),
    val fireOnJoin: Boolean = true,
) : AudienceEntry,
    ChainEntry

@ReferenceContract("01b2c4a1-6e10-7c35-9a41-5d0f4be27a03")
interface AudienceTreeContract : LiveNeeds {
    interface Parent : Many<AudienceEntry>

    interface Child : Many<AudienceChild>
}

/** A folder with a tab: something that holds players. */
private val folder =
    PresentationShape(
        top =
            edge {
                straight(Share(0.42, atMost = 96.0))
                curve(depth = 7.0, length = 16.0)
                straight()
            },
    )

object AudienceCard : Authoring {
    val card = AudienceEntryDefinition.canvasCard { outline(folder) }
}

object AudienceXRay : Authoring {
    val xray =
        AudienceEntryDefinition.xray {
            now("Inside")
            otherwise(outcome.orIfBlank("Outside"))
        }
}

object FormulaAudienceAbout : Authoring {
    val about = FormulaAudienceEntryDefinition.about { summary(criterion.input.formulaSource()) }
}

object TriggerAudienceAbout : Authoring {
    val about =
        TriggerAudienceEntryDefinition.about {
            summary(expressions.onEnter.size.toText() + " on enter, " + expressions.onExit.size.toText() + " on leave")
        }
}
