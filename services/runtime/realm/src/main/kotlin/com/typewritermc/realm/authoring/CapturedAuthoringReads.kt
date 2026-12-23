package com.typewritermc.realm.authoring

import com.typewritermc.authoring.ReadContext
import com.typewritermc.authoring.edit.AuthoredViewReads
import com.typewritermc.authoring.edit.MissingSelectionPredicateEvaluator
import com.typewritermc.authoring.edit.SelectionPredicateEvaluator
import com.typewritermc.authoring.edit.ViewReadLimits
import com.typewritermc.realm.catalog.ViewCatalogLease
import com.typewritermc.realm.catalog.code
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.DerivedOrigin
import com.typewritermc.types.catalog.contentTypesOf
import skirout.kernel.v1.resource_id.ResourceId

/** Reads a view of the realm's store. What a view alone cannot say, such as what a bind computes, its [recorder] answers from the graph. */
class CapturedAuthoringReads internal constructor(
    original: AuthoringView,
    internal val recorder: ObservationRecorder = DefaultObservationRecorder(),
    predicates: SelectionPredicateEvaluator = MissingSelectionPredicateEvaluator,
    limits: ViewReadLimits = ViewReadLimits(),
    readContext: ReadContext = original.readContext,
    reading: () -> AuthoringView = { original },
) : AuthoredViewReads<AuthoringView>(original, recorder, predicates, limits, readContext, reading) {
    private var builtCatalog: Pair<AuthoringView, ViewCatalogLease>? = null

    /**
     * This reader's catalog: the code catalog plus what the view it reads declares, recording each declaration and held
     * type it reaches. Each staged view gets its own, so an operation reads what it staged.
     */
    internal val viewCatalog: ViewCatalogLease
        get() {
            val view = view
            builtCatalog?.takeIf { it.first === view }?.let { return it.second }
            val resources = view.resources
            return ViewCatalogLease(original.catalog.code, contentTypesOf(resources::get, derivedTypes, ::observeInput)).also {
                builtCatalog = view to it
            }
        }

    override val typeCatalog: CheckedCatalog get() = viewCatalog.checked

    override val nativeBindings: NativeBindingRegistry get() = viewCatalog.nativeBindings

    /** What the binds of this reader's catalog compute, as its recorder answers them. */
    internal val derivedTypes: DerivedOrigin get() = DerivedOrigin { owner, key -> recorder.answer(this, DerivedTypeOf(owner, key)) }

    override fun owner(resource: ResourceId): ResourceId? = recorder.answer(this, OwnerOf(resource))

    /** Where graph reads of this reader read a node. */
    internal val graphLinks = GraphLinks { resource, selection -> recorder.answer(this, LinksAt(resource, selection)) }
}
