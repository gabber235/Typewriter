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
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse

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
 * How this Realm starts a new record of each published type a creator can make: its starting fields, and the inputs it
 * still asks for. A type with arguments starts once for each choice of them the saved resources made.
 */
suspend fun RealmFixture.panelStarts(): List<PreparationDraft> {
    val types = panelCatalog().types.map { it.definition }
    val plain =
        types
            .filter { type ->
                val shape = type.representation as? RepresentationTemplate.RecordWrapper
                shape?.value?.form == RecordForm.CONCRETE && type.parameters.isEmpty() && viewCatalog.isReady(type.id)
            }.map { TypeSelection.of(it.id) }
    val chosen = types.filter { type -> type.parameters.isNotEmpty() && type.parameters.none { it.derived } }.map { it.id }.toSet()
    val applied =
        resources.values
            .map { it.configuration }
            .filter { it.definition in chosen }
            .distinct()
    return (plain + applied).map { start(PreparationTarget.RecordWrapper(it)) }
}

/** What the Realm starts a value of [type] with, unfilled where only a creator can choose. */
suspend fun RealmFixture.startOf(type: TypeUse): DataValue =
    (start(PreparationTarget.ValueWrapper(type)).content as PreparedContent.ValueWrapper).value

private suspend fun RealmFixture.start(target: PreparationTarget): PreparationDraft {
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
            error("The Realm cannot start $target: $prepared")
        }
    }
}
