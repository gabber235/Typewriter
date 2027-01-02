package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.values.player
import com.typewritermc.events.Candidate
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.PlayerContext
import com.typewritermc.events.Rule
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.live.Watched
import com.typewritermc.live.WatchedEntry
import com.typewritermc.presentation.about
import com.typewritermc.presentation.formulaSource
import com.typewritermc.presentation.summary
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Changes
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Runs its links each time [formula] becomes true for a player. One that is true already when they join has not become
 * true, and quitting is no change.
 */
@TypewriterType(id = "2b97cf4f629340bc8cb1b60e6f6f4896")
@TypewriterDisplay(name = "Formula Event", description = "Runs when a formula becomes true for a " +
    "player. It won't run at login if the formula is already true.", icon = "mdi:function-variant")
data class FormulaEventEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    val formula: Var<Boolean, PlayerContext>,
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : Linking,
    Changing,
    WatchedEntry

@Rule
suspend fun Changed<Watched<Boolean>>.start(entry: Candidate<FormulaEventEntry>) {
    if (new.value) entry.fire(protagonistOutput.of(entry.player()))
}

object FormulaEventEntryAbout : Authoring {
    val about = FormulaEventEntryDefinition.about { summary(formula.input.formulaSource()) }
}
