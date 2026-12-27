package com.typewritermc.realm.operation

import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.derived
import com.typewritermc.realm.edit.judgeSave
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.kernel.v1.resource_id.ResourceId

/** Signals that a caller must refresh saved state before inspecting its proposed overlay. */
internal class StaleOperationObservation(
    val actual: String,
) : IllegalStateException("The saved authoring observation changed")

/**
 * A caller's working observation: the saved observation it [confirmed], plus the unsaved [upserts] and [removals] it
 * overlays on it.
 */
internal data class WorkingObservation(
    val confirmed: String,
    val upserts: Map<ResourceId, AuthoringRecord> = emptyMap(),
    val removals: Set<ResourceId> = emptySet(),
)

/**
 * Runs [body] against the caller's [working] observation once its catalog and saved observation are confirmed. The saved
 * view stays leased while [body] runs, and the view store is not held.
 */
internal inline fun <T> AuthoringViewStore.observe(
    expectedCatalog: CatalogGeneration,
    working: WorkingObservation,
    body: (AuthoringView) -> T,
): T = observeOver(expectedCatalog, working) { _, view -> body(view) }

/** Runs [body] as [observe] does, also given the saved view that the caller's edits overlay. */
internal inline fun <T> AuthoringViewStore.observeOver(
    expectedCatalog: CatalogGeneration,
    working: WorkingObservation,
    body: (saved: AuthoringView, view: AuthoringView) -> T,
): T =
    capture().use { lease ->
        if (lease.root.catalog.generation != expectedCatalog) throw OperationCatalogChanged(lease.root.catalog.generation)
        body(lease.root, lease.operationObservation(working))
    }

/** Materializes the caller's [working] baseline while the saved view's catalog remains leased. */
internal fun AuthoringLease.operationObservation(working: WorkingObservation): AuthoringView {
    val (confirmedObservation, upserts, removals) = working
    if (confirmedObservation != root.observationId) throw StaleOperationObservation(root.observationId)
    require(upserts.size + removals.size <= 100_000) { "The operation overlay is too large" }
    require(upserts.keys.intersect(removals).isEmpty()) { "An overlay cannot replace and remove the same resource" }
    require((upserts.keys + removals).all { it.value.isNotBlank() }) { "An overlay resource identity is empty" }
    require(removals.all { it in root.resources }) { "An overlay removes an unknown resource" }
    val changed = upserts.filter { (id, record) -> root.resources[id] != record }
    // The code catalog plus what this draft declares, judged by the same rule as a commit with root as the saved side.
    val overlay = root.derived(changed, removals, root.catalog, root.observationId)
    val problems = root.answers.counting(GraphOperation.OVERLAY_JUDGE) { work -> judgeSave(root, overlay, changed, work).problems }
    require(problems.isEmpty()) { "An overlay holds values or links the realm refuses: $problems" }
    return overlay
}
