package com.typewritermc.engine.audiences

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.pages.ManifestEntry
import com.typewritermc.engine.pages.ManifestPage
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.events.InteractionContext
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.live.DecidesLive
import com.typewritermc.live.LiveNeeds
import com.typewritermc.types.Many
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.time.Instant

/** What the criterion of an audience reads: the protagonist it is asked about, this engine and who can take a place. */
interface AudienceContext : InteractionContext {
    val engine: Engine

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

/**
 * A node of an audience tree. A protagonist is inside it only while inside one of the entries naming it as a child; an
 * entry nothing names is a root, and considers every protagonist its book applies to.
 */
interface AudienceEntry : ManifestEntry {
    val children: Set<Ref<AudienceTree.Parent, AudienceEntry>>
}

/** Holds the protagonists its parents hold for whom [criterion] is true. A criterion without a value holds nobody. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a01")
@TypewriterDisplay(
    name = "Formula Audience",
    description = "Holds the players a formula is true for.",
    icon = "mdi:account-filter",
    color = "#4CAF50",
)
data class FormulaAudienceEntry(
    override val page: Ref<PageElements.Element, ManifestPage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val children: Set<Ref<AudienceTree.Parent, AudienceEntry>> = emptySet(),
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
    description = "Starts its links when a player enters or leaves the audience above it.",
    icon = "mdi:account-arrow-right",
    color = "#4CAF50",
)
data class TriggerAudienceEntry(
    override val page: Ref<PageElements.Element, ManifestPage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val children: Set<Ref<AudienceTree.Parent, AudienceEntry>> = emptySet(),
    val onEnter: Set<Ref<AudienceTriggers.Audience, SequenceEntry>> = emptySet(),
    val onExit: Set<Ref<AudienceTriggers.Audience, SequenceEntry>> = emptySet(),
    val fireOnJoin: Boolean = true,
) : AudienceEntry

@ReferenceContract("01b2c4a1-6e10-7c35-9a41-5d0f4be27a03")
interface AudienceTreeContract : LiveNeeds {
    interface Parent : Many<AudienceEntry>

    interface Child : Many<AudienceEntry>
}

@ReferenceContract("01b2c4a1-6e10-7c35-9a41-5d0f4be27a04")
interface AudienceTriggersContract {
    interface Audience : Many<TriggerAudienceEntry>

    interface Trigger : Many<SequenceEntry>
}
