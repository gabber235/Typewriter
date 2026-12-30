package com.typewritermc.engine.values

import com.typewritermc.configurations.isOn
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.ConfigurationProblems
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.TypeDefinitionId

/** Check the assembled candidate before changing any live demand, sessions or published values. */
internal fun EngineState.requireConfigurations() {
    val publication = content.values ?: return
    if (publication.slots.isEmpty()) return
    val section = requireNotNull(publication.configurations) { "Expected one configurations section." }
    val slots = hashMapOf<TypeDefinitionId, Boolean>()
    val candidate = TrackedGraph(this)
    GraphWork.counted(record = {}) { work ->
        val reads = candidate.pin(work)
        for ((subject, record) in records) {
            val definition = record.configuration.definition
            val used =
                slots.getOrPut(definition) {
                    publication.slots.keys.any { publication.catalog.isNominalSubtype(definition, it.owner.definition) }
                }
            if (!used) continue
            val owner =
                requireNotNull(
                    publication.catalog
                        .completeTypeOf(subject, record.configuration)
                        ?.use
                        ?.named,
                ) {
                    "Incomplete configuration owner ${subject.value}."
                }
            for ((slot, id) in publication.slots) {
                if (!slot.isOn(owner, publication.catalog)) continue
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
