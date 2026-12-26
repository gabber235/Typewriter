package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.EventReason
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Output
import com.typewritermc.events.Rule
import com.typewritermc.events.Supplied
import com.typewritermc.events.Verdict
import com.typewritermc.events.deny
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.reflect.KClass

/** Starts its chain on every occurrence of [E] for which [condition] holds. */
@TypewriterType(id = EVENT_ENTRY_TYPE_ID)
@TypewriterDisplay(name = "Event", description = "Starts its links when the event happens.", icon = "mdi:lightning-bolt")
data class EventEntry<E : Event>(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
    val condition: Var<Boolean, EventContext<E>> = Var.Value(true),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

/**
 * Decides on every occurrence of [E] for which [condition] holds: while [cancel] holds it stops what caused the event.
 * Either way it starts its chain once the outcome stands.
 */
@TypewriterType(id = CANCELABLE_EVENT_ENTRY_TYPE_ID)
@TypewriterDisplay(name = "Cancelable Event", description = "Can stop the event, then starts its links.", icon = "mdi:cancel")
data class CancelableEventEntry<E : CancelableEvent>(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
    val condition: Var<Boolean, EventContext<E>> = Var.Value(true),
    val cancel: Var<Boolean, EventContext<E>> = Var.Value(false),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Triggerable

/** An event entry about this event starts its chain while its condition holds. */
@Rule
suspend fun <E : Event> E.start(entry: Candidate<EventEntry<E>>) {
    if (entry.condition()) entry.fire(produced())
}

/** A cancelable event entry about this event denies it while cancel holds, and starts its chain once the outcome stands. */
@Rule
suspend fun <E : CancelableEvent> E.rule(entry: Candidate<CancelableEventEntry<E>>): Verdict =
    when {
        !entry.condition() -> pass()
        entry.cancel() -> deny(EventReason(code = "cancelled", message = "${entry.name()} cancels this.")) { entry.fire(produced()) }
        else -> pass { entry.fire(produced()) }
    }

/** What an entry about events of [type] produces: the event, on every link it goes on through. */
internal fun <E : Event> eventOutput(type: KClass<E>): Output<E> = Output(EVENT, type.ruleType())

@Suppress("UNCHECKED_CAST")
private fun <E : Event> E.produced(): Supplied<E> = eventOutput(this::class as KClass<E>).of(this)

/** The name the event is read under, by the entry about it and by the entries after that one. */
internal const val EVENT = "event"

const val EVENT_ENTRY_TYPE_ID = "827a8d96758d41c8980c94ea0ec354df"
const val CANCELABLE_EVENT_ENTRY_TYPE_ID = "1811c5d4ec9742c495f359cffb0dce93"
