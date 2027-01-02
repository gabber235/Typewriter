package com.typewritermc.extensions.basic.entries.sequence.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.Changing
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.Linking
import com.typewritermc.engine.events.fire
import com.typewritermc.engine.events.protagonistOutput
import com.typewritermc.engine.events.runsForPlayer
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.Candidate
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.expression.shortcuts.plus
import com.typewritermc.expression.toText
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.extensions.basic.events.TickSubscription
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.about
import com.typewritermc.presentation.summary
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Starts its links for every player this engine holds whom its book applies to, once every [interval] server ticks
 * counted from the tick it went live. Each published entry is one [Tick] subscription, so the tick source counts only
 * the intervals that content uses.
 */
@TypewriterType(id = INTERVAL_EVENT_ENTRY_TYPE_ID)
@TypewriterDisplay(
    name = "Interval Event",
    description = "Follows the links for each player at regular intervals. At normal speed, 20 ticks take one second.",
    icon = "mdi:timer-sync-outline",
    color = Color.Hex.YELLOW,
)
data class IntervalEventEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val triggers: List<Link> = emptyList(),
    override val interval: Int = 20,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : Linking,
    Changing,
    TickSubscription

/**
 * Starts the entry's chain for every player this engine holds once its interval comes round. A tick has no subject, so
 * the protagonist parameter makes this run once for every held player, and the candidate is the entry the tick is for,
 * offered only to the players its book applies to.
 */
@Rule
suspend fun Tick<IntervalEventEntry>.start(
    protagonist: Protagonist,
    entry: Candidate<IntervalEventEntry>,
) {
    entry.fire(protagonistOutput.of(protagonist))
}

/** An interval starts chains of its own, without an entry before it. */
@TypewriterDynamicProvider
object IntervalChains : DynamicProvider {
    override fun Dynamics.register() {
        begins(IntervalEventEntryDefinition.id)
        runsForPlayer(IntervalEventEntryFields.triggers)
        runsForPlayer(IntervalEventEntryFields.refused)
    }
}

const val INTERVAL_EVENT_ENTRY_TYPE_ID = "6bbaf8ac6ffc422abe9f7ec18dc8258a"

object IntervalEventEntryAbout : Authoring {
    val about = IntervalEventEntryDefinition.about { summary(expressions.interval.toText() + " ticks") }
}
