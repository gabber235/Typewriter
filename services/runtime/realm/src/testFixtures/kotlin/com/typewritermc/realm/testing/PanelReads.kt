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
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeSelection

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
 * How this Realm starts a new record of each published type a creator can make without choosing type arguments: its
 * starting fields, and the inputs it still asks for.
 */
suspend fun RealmFixture.panelStarts(): List<PreparationDraft> {
    val catalog = panelCatalog()
    val preparation = preparations(INITIALIZING)
    return catalog.types
        .map { it.definition }
        .filter { type ->
            val shape = type.representation as? RepresentationTemplate.RecordWrapper
            shape?.value?.form == RecordForm.CONCRETE && type.parameters.isEmpty() && viewCatalog.isReady(type.id)
        }.map { type ->
            val target = PreparationTarget.RecordWrapper(TypeSelection.of(type.id))
            val start = ValuePreparationRequest(catalog = catalog.generation, target = target, suppliedValue = null)
            when (val prepared = preparation.step(PreparationOperation.StartWrapper(start))) {
                is PrepareValueResult.ReadyWrapper -> {
                    PreparationDraft(
                        catalog = catalog.generation,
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
                    error("The Realm cannot start a ${type.id}: $prepared")
                }
            }
        }
}
