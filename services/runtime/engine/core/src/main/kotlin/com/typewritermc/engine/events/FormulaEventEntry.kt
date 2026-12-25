package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.Candidate
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.live.Watched
import com.typewritermc.live.WatchedEntry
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
@TypewriterDisplay(name = "Formula Event", description = "Starts its links when a formula becomes true.", icon = "mdi:function-variant")
data class FormulaEventEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    val formula: Var<Boolean, InteractionContext>,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable,
    WatchedEntry

@Rule
suspend fun Changed<Watched<Boolean>>.start(entry: Candidate<FormulaEventEntry>) {
    if (new.value) entry.fire()
}
