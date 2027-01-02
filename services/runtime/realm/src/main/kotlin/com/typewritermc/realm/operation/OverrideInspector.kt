package com.typewritermc.realm.operation

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.events.VariableOverrideDefinition
import com.typewritermc.events.VariableOverrideFields
import com.typewritermc.formula.execution.KeptPart
import com.typewritermc.formula.execution.keptParts
import com.typewritermc.formula.execution.overriddenField
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.bookOf
import com.typewritermc.realm.formula.on
import com.typewritermc.realm.formula.overridesOf
import com.typewritermc.realm.formula.priorityOf
import skirout.editor.v1.presentation.PresentationPartId
import skirout.editor.v1.resource_operations.InspectorField
import skirout.editor.v1.resource_operations.InspectorLayer
import skirout.editor.v1.resource_operations.InspectorSection
import skirout.editor.v1.resource_operations.InspectorSectionId
import skirout.editor.v1.resource_operations.InspectorWriter
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val overridePart = PresentationPartId(owner = VariableOverrideDefinition.id, name = "layers")

/** Why a variable reads as it does: the overrides of each value it keeps, down to what is saved. */
internal val overrideInspector =
    InspectorContribution(overridePart) { view, subject, _ ->
        view.read { graph -> with(graph) { listOfNotNull(view.overrideLayers(subject)) } }
    }

/** Nothing is said about a resource that no override changes. */
context(reads: RealmReads)
private fun AuthoringView.overrideLayers(subject: ResourceId): InspectorSection? {
    // The order in which a server applies them, from the last word down.
    val overrides =
        overridesOf(subject)
            .sortedWith(compareBy({ priorityOf(it) }, { it.value }))
            .reversed()
            .groupBy { valuesOf(reads).overriddenField(it) }
    val parts = keptParts(subject).distinctBy { it.name }.filter { it.id in overrides }
    if (parts.isEmpty()) return null
    return InspectorSection(
        id =
            InspectorSectionId(
                part = overridePart,
                subjectType = NamedTypeUse(definition = VariableOverrideDefinition.id, arguments = emptyList()),
            ),
        sources = parts.flatMap { overrides.getValue(it.id) },
        local = null,
        fields = parts.map { part -> layered(part, overrides.getValue(part.id)) },
        writer = InspectorWriter.READ_ONLY,
    )
}

context(reads: RealmReads)
private fun AuthoringView.layered(
    part: KeptPart,
    overrides: List<ResourceId>,
): InspectorField {
    val changed =
        overrides.mapNotNull { override ->
            val at = VariableOverrideFields.result.path.on(override)
            val during = facts.value(VariableOverrideFields.during.path.on(override))
            facts.value(at)?.let { InspectorLayer(at = at, value = it, during = during, book = bookOf(override), owner = null) }
        }
    val saved = facts.value(part.default)?.let { InspectorLayer(at = part.default, value = it, during = null, book = null, owner = null) }
    return InspectorField(
        path = ValuePath.root.field(part.name.ifEmpty { VALUE }),
        type = part.type,
        layers = changed + listOfNotNull(saved),
        expandable = false,
        canPin = false,
    )
}

/** What a variable of one value calls it. */
private const val VALUE = "value"
