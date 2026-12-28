package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.events.StoredVariableFields
import com.typewritermc.formula.Fields
import com.typewritermc.formula.HeldField
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.execution.holdsFields
import com.typewritermc.formula.execution.variableRows
import com.typewritermc.formula.execution.variablesOfThings
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with what the variable [resource] holds: a field without a name of its own, since `club.bank` finds a field
 * and a key by name, and a type that is the things of no variable that holds fields, such as one that holds one value by now. Read through
 * [EntryFindings], which asks only a variable.
 */
internal data class HoldsFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        if (!valuesOf(reads).writable(resource)) return emptyList()
        val at = valuesOf(reads).variableRows(resource.toResourceId()).path.on(resource)
        val holds = read(at) ?: return emptyList()
        if (!holdsFields(resource)) return listOfNotNull(unfitThing(holds, at))
        val list = at.path.field(Fields::fields.name)
        val keys = read(StoredVariableFields.keys.path.on(resource))?.parameters().orEmpty()
        val taken = keys.associateTo(hashMapOf()) { it.name to "A key of this variable" }
        return (read(list.on(resource))?.unwrapNamed() as? DataValue.ListValueWrapper)?.value?.items.orEmpty().flatMap { item ->
            val field = list.item(item.id)
            listOfNotNull(nameFinding(field.field(HeldField::name.name).on(resource), taken), unfitThing(item.value, field.on(resource)))
        }
    }

    context(reads: RealmReads)
    private fun nameFinding(
        at: ValueLocation,
        taken: MutableMap<String, String>,
    ): ContentFinding? {
        val name = (read(at) as? DataValue.StringValueWrapper)?.value ?: return null
        if (name.isBlank()) return ContentFinding(FIELD_NAME, "A field needs a name.", at)
        val other = taken.putIfAbsent(name, "Another field") ?: return null
        return ContentFinding(FIELD_NAME, "$other is already called `$name`.", at)
    }

    context(reads: RealmReads)
    private fun unfitThing(
        value: DataValue,
        at: ValueLocation,
    ): ContentFinding? {
        val types =
            (value as? DataValue.NamedWrapper)
                ?.value
                ?.actualType
                ?.arguments
                .orEmpty()
        val things = types.flatMapTo(linkedSetOf()) { it.variablesOfThings() }
        if (null in things) return ContentFinding(HELD_TYPE, "This is a thing of no variable, so nothing can be stored here.", at)
        val gone = things.filterNotNull().firstOrNull { valuesOf(reads).writable(it) && !holdsFields(it) } ?: return null
        return ContentFinding(HELD_TYPE, "`${nameOf(gone)}` holds one value, so its name is no type.", at)
    }

    context(reads: RealmReads)
    private fun read(at: ValueLocation): DataValue? = (tracked().authoredValue(at) as? Availability.Available)?.value
}

private const val FIELD_NAME = "field_name"
private const val HELD_TYPE = "held_type"
