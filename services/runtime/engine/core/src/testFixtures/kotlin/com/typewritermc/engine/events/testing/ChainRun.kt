package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.events.EventContext
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist

/**
 * Chains that reach [action], an extension's action published over [catalog], from a step that starts on [Said]: each
 * [run] starts one chain for a protagonist and returns the names of the [steps] it reached, in order. Each step is an
 * event entry that only a link reaches; the action's links name them. [parts] are the handlers under test, such as the
 * action's generated handler plan. The action's resource id is [ACTION].
 */
class ChainRun(
    action: PublishedResource,
    steps: List<String>,
    catalog: FixtureCatalog,
    vararg parts: EnginePart,
    resources: List<PublishedResource> = emptyList(),
    held: Set<Protagonist> = setOf(protagonist("alex")),
) : AutoCloseable {
    private val said = plainSource(Said::class)
    private val reached = StepsReached()
    private val events = EventHarness(said, Event_startHandler(), reached.handler, *parts, held = held)

    init {
        require(action.id == ACTION) { "The action's resource id is $ACTION." }
        val never = Var.Value<Boolean, EventContext<Said>>(false)
        events.publish(
            FormulaPublication(
                saidEntry("start", next = listOf(ACTION)),
                action,
                *resources.toTypedArray(),
                *steps.distinct().map { saidEntry(it, never) }.toTypedArray(),
                catalog = catalog,
            ).content(),
        )
    }

    /** Starts one chain into the action and returns the steps it reached. */
    suspend fun run(subject: Protagonist = protagonist("alex")): List<String> {
        reached.names.clear()
        said.fire(Said(subject, "go"))
        // One tick per link level: the start, the action, and the steps the action fired.
        repeat(LEVELS) { events.tick() }
        return reached.names.toList()
    }

    override fun close() = events.close()

    companion object {
        /** The resource id the action is published under, which the start's link names. */
        const val ACTION: String = "action"

        private const val LEVELS = 3
    }
}
