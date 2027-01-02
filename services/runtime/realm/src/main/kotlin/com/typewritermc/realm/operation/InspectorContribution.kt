package com.typewritermc.realm.operation

import com.typewritermc.formula.values.storedAt
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.named
import skirout.editor.v1.presentation.PresentationPartId
import skirout.editor.v1.resource_operations.InspectorExpansion
import skirout.editor.v1.resource_operations.InspectorField
import skirout.editor.v1.resource_operations.InspectorLayer
import skirout.editor.v1.resource_operations.InspectorSection
import skirout.editor.v1.resource_operations.InspectorSectionId
import skirout.editor.v1.resource_operations.InspectorWriter
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** Computes sections in the lifetime of one working observation. No edit context is provided. */
internal class InspectorContribution(
    val part: PresentationPartId,
    val project: (AuthoringView, ResourceId, InspectorExpansion?) -> List<InspectorSection>,
)

/** Each contribution owns its part. An expansion can only return the requested record and its direct children. */
internal class InspectorContributions(
    contributions: List<InspectorContribution>,
) {
    private val byPart = contributions.associateBy { it.part }

    init {
        require(byPart.size == contributions.size) { "Inspector contributions require unique part identities." }
    }

    fun inspect(
        view: AuthoringView,
        subject: ResourceId,
        expand: InspectorExpansion?,
    ): List<InspectorSection> {
        require(subject in view.resources) { "The inspected resource is missing." }
        val providers = if (expand == null) byPart.values else listOf(requireNotNull(byPart[expand.section.part]))
        val ids = mutableSetOf<InspectorSectionId>()
        return providers.flatMap { provider ->
            provider.project(view, subject, expand).onEach { section ->
                require(section.id.part == provider.part && ids.add(section.id)) { "Invalid inspector section identity." }
                require(expand == null || section.id == expand.section) { "The expanded section changed." }
                require(section.fields.distinctBy { it.path }.size == section.fields.size) { "Repeated inspector field." }
                val parent = expand?.path?.segments.orEmpty()
                require(section.fields.all { it.path.segments.dropLast(1) == parent && it.path.segments.isNotEmpty() })
            }
        }
    }
}

/** A read only projection borrows the checked type and value of each selected position. */
internal fun AuthoringView.readOnlySection(
    part: PresentationPartId,
    resource: ResourceId,
    paths: List<ValuePath>,
): InspectorSection {
    val record = requireNotNull(resources[resource])
    val type =
        requireNotNull(
            catalog.checked
                .completeTypeOf(resource, record.configuration)
                ?.use
                ?.named,
        )
    val fields =
        paths.map { path ->
            val at = ValueLocation(resource = resource, path = path)
            val (declared, value) = requireNotNull(record.storedAt(resource, path, catalog.checked))
            val layer = InspectorLayer(at = at.takeIf { facts.value(it) != null }, value = value, during = null, book = null, owner = null)
            InspectorField(path = path, type = declared, layers = listOf(layer), expandable = false, canPin = false)
        }
    return InspectorSection(
        id = InspectorSectionId(part = part, subjectType = type),
        sources = listOf(resource),
        local = null,
        fields = fields,
        writer = InspectorWriter.READ_ONLY,
    )
}
