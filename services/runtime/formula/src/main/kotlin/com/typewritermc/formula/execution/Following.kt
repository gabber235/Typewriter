package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.PREVIOUS_VALUE
import com.typewritermc.events.VARIABLE_CHANGE
import com.typewritermc.events.VARIABLE_MOMENT
import com.typewritermc.events.VariableOverrideDefinition
import com.typewritermc.events.VariableOverrideFields
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.check.fieldsRead
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

// An entry that follows a variable reads the keys of that by name, and its value: the thing itself when it holds fields. Its
// links are given the same.

/** The [variable] that the formulas in the [fields] of a resource are about. */
internal data class AboutVariable(
    val variable: ResourceId,
    val fields: List<ValuePath>,
    /**
     * Whether what they call `value` is the thing itself when the variable holds fields. When not, `value` is one of those
     * fields, and the name of the key Typewriter fills in is the thing.
     */
    val asThing: Boolean = true,
)

/**
 * Which formulas of [resource], a [type], are about a variable: its own requirements, what a thing of the game says itself,
 * those of an event that follows one, or those of an override of one.
 */
internal fun ValueReads.aboutVariable(
    resource: ResourceId,
    type: TypeDefinitionId,
): AboutVariable? {
    requirements(resource)?.let { return AboutVariable(resource, listOf(it.path)) }
    storedExport(resource)?.takeIf { it.given }?.let { return AboutVariable(resource, listOf(it.holds)) }

    fun following(
        variable: ValuePath,
        fields: List<ValuePath>,
    ): AboutVariable? = linked(ValueLocation(resource = resource, path = variable))?.let { AboutVariable(it, fields) }
    return when {
        catalog.isNominalSubtype(type, VariableSubscriberDefinition.id) -> {
            val reads = listOf(VariableSubscriberFields.condition.path, VariableSubscriberFields.changes.path)
            following(VariableSubscriberFields.variable.path, reads)
        }

        catalog.isNominalSubtype(type, DeadlineSubscriberDefinition.id) -> {
            following(DeadlineSubscriberFields.variable.path, listOf(DeadlineSubscriberFields.changes.path))
        }

        catalog.isNominalSubtype(type, VariableOverrideDefinition.id) -> {
            val reads = listOf(VariableOverrideFields.during.path, VariableOverrideFields.result.path)
            following(VariableOverrideFields.variable.path, reads)?.copy(asThing = false)
        }

        else -> {
            null
        }
    }
}

private fun ValueReads.linked(at: ValueLocation): ResourceId? {
    val link = (value(at) as? Availability.Available)?.value?.unwrapNamed()
    return (link as? DataValue.LinkWrapper)?.value?.target?.resource
}

/**
 * The fields of a thing whose change starts the event [resource], which are those its condition reads of `value` and
 * `previous`. Null is every one, as when it has no condition or asks about the thing as a whole.
 */
data class StartingFields(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, Set<String>?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Set<String>? {
        val condition = ValueLocation(resource = resource, path = VariableSubscriberFields.condition.path)
        val site = reads.read(FormulasIn(condition)).singleOrNull() ?: return null
        return reads.read(CheckFormula(site.at))?.fieldsRead(setOf(KEPT_VALUE, PREVIOUS_VALUE))
    }
}

/** The record of what a change of the variable [resource] gives by name. */
internal fun changeType(resource: ResourceId): TypeUse = TypeDefinitionId.derived(resource, VARIABLE_CHANGE).use()

/** The record of what a moment in the variable [resource] gives by name. */
internal fun momentType(resource: ResourceId): TypeUse = TypeDefinitionId.derived(resource, VARIABLE_MOMENT).use()

/** What an event [reads] by name because of its variable, and what of that its links are [given], as text of portable values. */
class FollowedValues(
    val reads: Map<String, Any?>,
    val given: Map<String, String>,
)
