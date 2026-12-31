package com.typewritermc.realm.testing

import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.counting
import com.typewritermc.realm.authoring.savedState
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.catalog.code
import com.typewritermc.realm.operation.INITIALIZING
import com.typewritermc.realm.operation.preparations
import com.typewritermc.types.catalog.isReady
import com.typewritermc.types.use
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PreparationDraft
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/** The catalog the panel fetches from this Realm. Only a Realm on a [RealmCatalog] publishes one. */
fun RealmFixture.panelCatalog(): EditorCatalog = views.read { (it.catalog.code as RealmCatalogLease).editorCatalog }

/** The whole saved state as the panel receives it, with what this Realm's checks found once they settled. */
suspend fun RealmFixture.panelState(): AuthoringState {
    checks.drain()
    return views.counting(GraphOperation.STATE_REPLY) { work ->
        views.read { it.savedState(checks::findings, AuthoringScope.WHOLE, owner.window, work) }
    }
}

/**
 * How this Realm starts everything the panel can make: each record type without type arguments, each resource type with
 * every argument a creator can choose, and what the saved resources chose where anything goes. Each holds its starting
 * fields and the inputs that are still open.
 */
suspend fun RealmFixture.panelStarts(): List<PreparationDraft> {
    val published = panelCatalog().types
    val (resources, values) =
        published
            .filter { type ->
                val shape = type.definition.representation as? RepresentationTemplate.RecordWrapper
                shape?.value?.form == RecordForm.CONCRETE && viewCatalog.isReady(type.definition.id)
            }.partition { it.searchKey != null }
    val simple = values.filter { it.definition.parameters.isEmpty() }
    val plain = simple.map { PreparationTarget.RecordWrapper(TypeSelection.of(it.definition.id)) }
    val arguments = simple.filter { it.display.description.isNotBlank() }.map { it.definition.id.use() }
    val chosen =
        this.resources.values
            .map { it.configuration }
            .distinct()
            .groupBy { it.definition }
    val made =
        resources.flatMap { type ->
            val open =
                type.definition.parameters
                    .withIndex()
                    .filterNot { it.value.derived }
            val selection = TypeSelection.of(type.definition.id)
            when {
                open.isEmpty() -> {
                    listOf(selection)
                }

                open
                    .singleOrNull()
                    ?.value
                    ?.bounds
                    ?.isNotEmpty() == true -> {
                    arguments.map { selection.copy(arguments = listOf(ChosenArgument(parameter = open.single().index, type = it))) }
                }

                else -> {
                    chosen[type.definition.id].orEmpty()
                }
            }
        }
    return plain.map { start(it) } +
        // A bound refuses most arguments, and such a type cannot be made.
        made.mapIndexedNotNull { index, selection ->
            startOrNull(PreparationTarget.createResource(id = ResourceId(value = "start-$index"), configuration = selection))
        }
}

/** What the Realm starts a value of [type] with, unfilled where only a creator can choose. */
suspend fun RealmFixture.startOf(type: TypeUse): DataValue =
    (start(PreparationTarget.ValueWrapper(type)).content as PreparedContent.ValueWrapper).value

private suspend fun RealmFixture.start(target: PreparationTarget): PreparationDraft =
    startOrNull(target) ?: error("The Realm cannot start $target")

private suspend fun RealmFixture.startOrNull(target: PreparationTarget): PreparationDraft? {
    val request = ValuePreparationRequest(catalog = generation, target = target, suppliedValue = null)
    return when (val prepared = preparations(INITIALIZING).step(PreparationOperation.StartWrapper(request))) {
        is PrepareValueResult.ReadyWrapper -> {
            PreparationDraft(
                catalog = generation,
                target = target,
                content = prepared.value.content,
                requiredInputs = emptyList(),
                findings = prepared.value.findings,
            )
        }

        is PrepareValueResult.NeedsInputWrapper -> {
            prepared.value
        }

        else -> {
            null
        }
    }
}
