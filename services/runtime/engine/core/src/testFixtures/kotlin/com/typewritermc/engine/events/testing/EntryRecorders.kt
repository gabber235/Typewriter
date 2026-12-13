package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.EventContext
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.formula.Var
import java.util.concurrent.CopyOnWriteArrayList

/** An after handler on every step a chain fired into an [EventEntry], recording each and then running [onStep] on it. */
class StepsReached(
    private val onStep: suspend (Triggered<EventEntry<*>>) -> Unit = {},
) {
    /** The name of each step reached, in order. */
    val names: MutableList<String> = CopyOnWriteArrayList()

    val handler =
        after(TriggeredEvent::class, Param.Triggered(EventEntry::class)) { _, values ->
            @Suppress("UNCHECKED_CAST")
            val step = values.single() as Triggered<EventEntry<*>>
            names += step.entry.name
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
