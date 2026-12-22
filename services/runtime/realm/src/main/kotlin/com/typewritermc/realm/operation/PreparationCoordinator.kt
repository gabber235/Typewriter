package com.typewritermc.realm.operation

import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.InitializationRuntime
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.type_catalog.CatalogGeneration

internal fun interface PreparationEvaluator {
    suspend fun evaluate(
        operation: PreparationOperation,
        catalog: AuthoringCatalogLease,
    ): PrepareValueResult
}

/** Starts each field as its type and its authoring rules say. */
internal val INITIALIZING =
    PreparationEvaluator { operation, catalog ->
        DefaultInitializationRuntime(catalog.checked, catalog.nativeBindings).step(operation)
    }

internal class PreparationCatalogChanged(
    val actual: CatalogGeneration,
) : IllegalStateException("The active catalog changed to ${actual.value}.")

/**
 * Evaluates value preparation against the current view's catalog, so a value can name what creators declared and a new
 * resource has the types computed from its content. Callers retain the prepared value.
 */
internal class PreparationCoordinator(
    private val capture: () -> AuthoringLease,
    private val evaluator: PreparationEvaluator,
) : InitializationRuntime {
    override suspend fun step(operation: PreparationOperation): PrepareValueResult =
        capture().use { snapshot ->
            val active = snapshot.root.catalog
            val generation =
                when (operation) {
                    is PreparationOperation.StartWrapper -> operation.value.catalog
                    is PreparationOperation.ResumeWrapper -> operation.value.draft.catalog
                    else -> unknownVariant(operation)
                }
            if (generation != active.generation) throw PreparationCatalogChanged(active.generation)
            evaluator.evaluate(operation, active)
        }
}
