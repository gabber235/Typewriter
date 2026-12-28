package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass

/** A verdict handler on [event] taking every [EventEntry] as a candidate, about it when [ofEvent], recording whom each ran for. */
class CandidatesRan<E : Event>(
    event: KClass<E>,
    ofEvent: Boolean = true,
) {
    /** The subject of each candidate, in the order they ran. */
    val subjects: MutableList<Identity?> = CopyOnWriteArrayList()

    val handler =
        verdict(event, Param.Candidate(EventEntry::class.ruleType(), ofEvent = ofEvent)) { _, values ->
            subjects += (values.single() as Candidate<*>).subject
            pass()
        }
}

/** An after handler on every [StepEntry] a chain reached, recording each and then running [onStep] on it. */
class StepsReached(
    private val onStep: suspend (Triggered<StepEntry>) -> Unit = {},
) {
    /** The name of each step reached, in order. */
    val names: MutableList<String> = CopyOnWriteArrayList()

    /** Each step reached with the subject it ran for, in order. */
    val runs: MutableList<Pair<String, Identity?>> = CopyOnWriteArrayList()

    val handler =
        after(TriggeredEvent::class, Param.Triggered(StepEntry::class.ruleType())) { _, values ->
            @Suppress("UNCHECKED_CAST")
            val step = values.single() as Triggered<StepEntry>
            names += step.event.entry.name
            runs += step.event.entry.name to step.subject
            onStep(step)
        }
}

/**
 * One case of a cancelable event entry about [Said]: its [condition] and whether it [cancel]s, and what follows, whether
 * the event was [denied] and the [steps] its chain reached.
 */
data class RuleCase(
    val name: String,
    val condition: Var<Boolean, EventContext<Said>>,
    val cancel: Boolean,
    val denied: Boolean,
    val steps: List<String>,
)
