package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.append
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.events.PriorityDefinition
import com.typewritermc.events.PriorityFields
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.InstancePath
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** The priority of the copy of [resource] at [path], from the closest set of the configurations [section] that has one. */
data class PriorityOf(
    val section: ResourceId,
    val resource: ResourceId,
    val path: InstancePath = InstancePath(),
) : Query<ValueSource, Int> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Int {
        val field = PriorityFields.priority.path
        val sets = reads.read(ConfigurationSources(section, PriorityDefinition.appliedRecord.use, resource, path))
        val set = sets.firstNotNullOfOrNull { numberAt(ValueLocation.of(it).field("values").append(field)) }
        val unset = ValueLocation(resource = section, path = field)
        return set ?: reads
            .read(ConfigurationDefault(PriorityDefinition.appliedRecord, unset))
            ?.stored
            ?.second
            ?.number ?: 0
    }

    context(reads: QueryReads<ValueSource>)
    private fun numberAt(at: ValueLocation): Int? = (valuesOf(reads).value(at) as? Availability.Available)?.value?.number
}

private val DataValue.number: Int? get() = (this as? DataValue.IntegerWrapper)?.value?.toIntOrNull()
