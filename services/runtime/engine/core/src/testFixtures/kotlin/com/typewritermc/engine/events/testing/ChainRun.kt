package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist

/**
 * Chains that reach [action], an extension's action published over [catalog], from a step that starts on [Said]: each
 * [run] starts one chain for a protagonist and returns the names of the [steps] it reached, in order. Each step is a
 * [stepEntry][com.typewritermc.engine.values.testing.stepEntry]; the action's links name them. [parts] are the handlers under test, such as the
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
        events.publish(
            FormulaPublication(
                saidEntry("start", next = listOf(ACTION)),
                action,
                *resources.toTypedArray(),
                *steps.distinct().map { stepEntry(it) }.toTypedArray(),
                catalog = catalog,
            ).content(),
        )
    }

    /** Starts one chain into the action and returns the steps it reached. */
    suspend fun run(subject: Protagonist = protagonist("alex")): List<String> {
        reached.names.clear()
        reached.runs.clear()
        said.fire(Said(subject, "go"))
        // One tick per link level: the start, the action, and the steps the action fired.
        repeat(LEVELS) { events.tick() }
        return reached.names.toList()
    }

    /** Each step the last run reached, with whom it ran for. */
    val runs: List<Pair<String, Identity?>> get() = reached.runs.toList()

    override fun close() = events.close()

    companion object {
        /** The resource id the action is published under, which the start's link names. */
        const val ACTION: String = "action"

        private const val LEVELS = 3
    }
}
