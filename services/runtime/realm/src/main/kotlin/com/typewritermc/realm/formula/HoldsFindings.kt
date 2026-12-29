package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.events.StoredVariableFields
import com.typewritermc.formula.Fields
import com.typewritermc.formula.HeldField
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.formula.execution.holdsFields
import com.typewritermc.formula.execution.variableRows
import com.typewritermc.formula.execution.variablesOfThings
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with what the variable [resource] holds: a field without a name of its own, since `club.bank` finds a
 * field, a key and a variable with the club as its first key by name, a type that is the things of no variable that holds
 * fields, such as one that holds one value by now, and a thing that has to be there, since it can be dropped. Read through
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
        if (ReadAs.of(name) != null) {
            return ContentFinding(
                FIELD_NAME,
                "`$name` right behind a variable says which value of it you want, so no field can be called that.",
                at,
            )
        }
        val other = taken.putIfAbsent(name, "Another field")
        if (other != null) return ContentFinding(FIELD_NAME, "$other is already called `$name`.", at)
        if (valuesOf(reads).names(at, name).none { isKeyedByThis(it) }) return null
        val message = "The variable `$name` has this as its first key, so `.$name` after one could mean both."
        return ContentFinding(FIELD_NAME, message, at)
    }

    context(reads: RealmReads)
    private fun isKeyedByThis(variable: ResourceId): Boolean {
        if (!valuesOf(reads).writable(variable)) return false
        val first = read(StoredVariableFields.keys.path.on(variable))?.parameters()?.firstOrNull() ?: return false
        return first.type.variablesOfThings() == setOf(resource)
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
        val problem =
            thingProblem(types)
                ?: "What this points to can be dropped, so it needs a type that can be empty: add a `?`, or use a list."
                    .takeIf { types.any { valuesOf(reads).catalog.needsThing(it) } }
        return problem?.let { ContentFinding(HELD_TYPE, it, at) }
    }

    context(reads: RealmReads)
    private fun read(at: ValueLocation): DataValue? = (tracked().authoredValue(at) as? Availability.Available)?.value
}

/** Why one of [types] names no things that can be there, or null when each names those of a variable with fields, or none. */
context(reads: RealmReads)
internal fun thingProblem(types: List<TypeUse>): String? {
    val things = types.flatMapTo(linkedSetOf()) { it.variablesOfThings() }
    if (null in things) return "This is a thing of no variable, so nothing can be stored here."
    val gone = things.filterNotNull().firstOrNull { valuesOf(reads).writable(it) && !holdsFields(it) } ?: return null
    return "`${nameOf(gone)}` holds one value, so its name is no type."
}

/** Whether a value of [type] is nothing without a thing it points to. A list or a map only loses that thing. */
private fun CheckedCatalog.needsThing(
    type: TypeUse,
    seen: MutableSet<TypeUse> = hashSetOf(),
): Boolean {
    if (type is TypeUse.NullableWrapper || type.variablesOfThings().isEmpty() || !seen.add(type)) return false
    if (type.named?.definition == ThingDefinition.id) return true
    val shape = (resolve(type) as? Resolution.Ready)?.value?.schema?.representation as? ResolvedRepresentation.RecordWrapper
    return shape
        ?.value
        ?.fields
        .orEmpty()
        .any { needsThing(it.type, seen) }
}

private const val FIELD_NAME = "field_name"
private const val HELD_TYPE = "held_type"
