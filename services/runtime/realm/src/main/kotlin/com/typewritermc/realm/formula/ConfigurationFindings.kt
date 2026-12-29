package com.typewritermc.realm.formula

import com.typewritermc.authoring.of
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.isOn
import com.typewritermc.formula.values.ConfigurationProblems
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.Singletons
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Judge the consumer even when only a supplying set changed. RealmStructure reports an absent section. */
internal data class ConfigurationFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val uses = extensions.configurations
        if (uses.isEmpty()) return emptyList()
        val owner = RealmValueReads(reads).resourceType(resource)?.use?.named ?: return emptyList()
        val slots = uses.filter { it.use.isOn(owner, tracked().typeCatalog) }.ifEmpty { return emptyList() }
        val section = reads.read(Singletons.row(ConfigurationsDefinition.id))?.values?.singleOrNull() ?: return emptyList()
        return slots.flatMap { slot ->
            val sources = ConfigurationSources(section, slot.use.style.use, resource)
            val declaration = slot.origin.owner
            reads.read(ConfigurationProblems(sources, declaration)).map { problem ->
                ContentFinding(
                    problem.code,
                    "Configuration ${declaration.localIdentity} field ${problem.field}. ${problem.message}",
                    ValueLocation.of(resource),
                )
            }
        }
    }
}
