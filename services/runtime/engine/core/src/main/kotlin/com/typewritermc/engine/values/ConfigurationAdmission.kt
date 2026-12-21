package com.typewritermc.engine.values

import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.ConfigurationProblems
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.named
import com.typewritermc.types.use

/** Check the assembled candidate before changing any live demand, sessions or published values. */
internal fun EngineState.requireConfigurations() {
    val publication = content.values ?: return
    if (publication.slots.isEmpty()) return
    val section = requireNotNull(publication.configurations) { "Expected one configurations section." }
    val uses = publication.slots.entries.groupBy { it.key.owner }
    val owners = uses.keys.mapTo(mutableSetOf()) { it.definition }
    val candidate = TrackedGraph(this)
    GraphWork.counted(record = {}) { work ->
        val reads = candidate.pin(work)
        for ((subject, record) in records) {
            if (record.configuration.definition !in owners) continue
            val type =
                requireNotNull(
                    publication.catalog.completeTypeOf(subject, record.configuration),
                ) { "Incomplete configuration owner ${subject.value}." }
            val owner = type.use.named
            for ((slot, id) in uses[owner].orEmpty()) {
                val sources = ConfigurationSources(section, slot.style.use, subject)
                val problems = reads.read(ConfigurationProblems(sources, id))
                require(problems.isEmpty()) {
                    "Configuration ${id.localIdentity} on ${subject.value} has errors. " +
                        problems.joinToString { "${it.field} ${it.message}" }
                }
            }
        }
    }
}
