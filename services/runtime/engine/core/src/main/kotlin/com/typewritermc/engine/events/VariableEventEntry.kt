package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.engine.pages.Variable
import com.typewritermc.events.Candidate
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Runs links on confirmed changes, including a clear, while this book applies to the player. */
@TypewriterType(id = "423a1a1b89954cbcb84b76672ea53d80")
@TypewriterDisplay(name = "Variable Event", description = "Starts its links when a variable changes.", icon = "mdi:variable")
data class VariableEventEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    val variable: Ref<VariableLinks.Event, Variable<*, *>>,
    val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

@TypewriterType(id = "946a1fa511ba4ff8a2df58c960537cd0")
data class VariableChanged<S : Any>(
    override val subscription: S,
    val player: Protagonist,
) : SubscribedEvent<S>

@Rule
suspend fun VariableChanged<VariableEventEntry>.start(entry: Candidate<VariableEventEntry>) {
    if (entry.condition()) entry.fire()
}

@ReferenceContract("63592f04f6184bdc9096491419ce4242")
interface VariableLinksContract {
    interface Event : Many<VariableEventEntry>

    interface Target : One<Variable<*, *>>
}
