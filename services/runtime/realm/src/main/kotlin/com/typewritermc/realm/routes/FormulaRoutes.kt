package com.typewritermc.realm.routes

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.CompletionKind
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.formulaComplete
import com.typewritermc.protocol.transport.generated.formulaDisplay
import com.typewritermc.protocol.transport.generated.formulaExplain
import com.typewritermc.protocol.transport.generated.formulaFix
import com.typewritermc.protocol.transport.generated.formulaTypes
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.edit.inputFixes
import com.typewritermc.realm.formula.completions
import com.typewritermc.realm.formula.explained
import com.typewritermc.realm.formula.formulaAt
import com.typewritermc.realm.formula.offeredTypes
import com.typewritermc.realm.formula.shown
import com.typewritermc.realm.operation.OperationCatalogChanged
import com.typewritermc.realm.operation.StaleOperationObservation
import com.typewritermc.realm.operation.observeOver
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutesBuilder
import com.typewritermc.types.requireValid
import skirout.editor.v1.authoring.AuthoringDiagnostic
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.formula.CompleteFormulaRequest
import skirout.editor.v1.formula.CompleteFormulaResponse
import skirout.editor.v1.formula.DisplayFormulaRequest
import skirout.editor.v1.formula.DisplayFormulaResponse
import skirout.editor.v1.formula.ExplainFormulaRequest
import skirout.editor.v1.formula.ExplainFormulaResponse
import skirout.editor.v1.formula.FormulaCompletion
import skirout.editor.v1.formula.FormulaCompletionKind
import skirout.editor.v1.formula.FormulaDisplayName
import skirout.editor.v1.formula.FormulaInputFix
import skirout.editor.v1.formula.FormulaTextNote
import skirout.editor.v1.formula.FormulaTextPart
import skirout.editor.v1.formula.FormulaTextProblem
import skirout.editor.v1.formula.FormulaTextSpan
import skirout.editor.v1.formula.OfferTypesRequest
import skirout.editor.v1.formula.OfferTypesResponse
import skirout.editor.v1.formula.PrepareInputFixesRequest
import skirout.editor.v1.formula.PrepareInputFixesResponse
import skirout.editor.v1.type_catalog.ValueLocation

/** Answers what a creator reads and can write in a formula, from the caller's working observation. */
internal class FormulaRoutes(
    private val views: AuthoringViewStore,
    private val address: RealmRouteScope,
) {
    fun register(builder: CommunicatorRoutesBuilder) =
        with(builder) {
            unary(address.formulaComplete) { call -> complete(call.request) }
            unary(address.formulaDisplay) { call -> display(call.request) }
            unary(address.formulaExplain) { call -> explain(call.request) }
            unary(address.formulaFix) { call -> fix(call.request) }
            unary(address.formulaTypes) { call -> offer(call.request) }
        }

    internal fun complete(request: CompleteFormulaRequest): CompleteFormulaResponse =
        try {
            require(request.source.length <= MAX_SOURCE) { "A formula is completed up to $MAX_SOURCE characters." }
            require(request.caret in 0..request.source.length) { "The caret stands outside the formula." }
            request.at.resource.requireValid()
            views.observeOver(request.generation, request.context.decodeWorkingContext()) { saved, view ->
                complete(request.at, request.source, request.caret, saved, view)
            }
        } catch (stale: StaleOperationObservation) {
            CompleteFormulaResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (changed: OperationCatalogChanged) {
            CompleteFormulaResponse.createCatalogChangedError(actualGeneration = changed.actual)
        } catch (invalid: IllegalArgumentException) {
            CompleteFormulaResponse.createInvalidError(diagnostics = listOf(invalid.diagnostic("invalid_completion")))
        }

    /** What fits at [caret] in [source], written at [at] in [view], which overlays the caller's edits on [saved]. */
    internal fun complete(
        at: ValueLocation,
        source: String,
        caret: Int,
        saved: AuthoringView,
        view: AuthoringView,
    ): CompleteFormulaResponse {
        val before = saved.formulaAt(at)
        val completions = view.read { reads -> with(reads) { at.completions(source, caret, before) } }
        requireNotNull(completions) { "There is no formula at this place." }
        return CompleteFormulaResponse.createCompletions(items = completions.map { it.toSkir() })
    }

    internal fun display(request: DisplayFormulaRequest): DisplayFormulaResponse =
        try {
            request.at.resource.requireValid()
            val shown =
                views.observeOver(request.generation, request.context.decodeWorkingContext()) { saved, view ->
                    val before = saved.formulaAt(request.at)
                    view.read { reads -> with(reads) { request.at.shown(before) } }
                }
            requireNotNull(shown) { "There is no formula at this place." }
            // Of an entry that is only shown and the name after it, the last is what the source has there.
            DisplayFormulaResponse.createDisplay(
                text = shown.text,
                names =
                    shown.stored
                        .zip(shown.references.map { it.at })
                        .toMap()
                        .map { (stored, at) -> FormulaDisplayName(stored = stored.toSkir(), shown = at.toSkir()) },
            )
        } catch (stale: StaleOperationObservation) {
            DisplayFormulaResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (changed: OperationCatalogChanged) {
            DisplayFormulaResponse.createCatalogChangedError(actualGeneration = changed.actual)
        } catch (invalid: IllegalArgumentException) {
            DisplayFormulaResponse.createInvalidError(diagnostics = listOf(invalid.diagnostic("invalid_display")))
        }

    internal fun explain(request: ExplainFormulaRequest): ExplainFormulaResponse =
        try {
            require(request.source.length <= MAX_SOURCE) { "A formula is explained up to $MAX_SOURCE characters." }
            request.at.resource.requireValid()
            val explained =
                views.observeOver(request.generation, request.context.decodeWorkingContext()) { saved, view ->
                    val before = saved.formulaAt(request.at)
                    view.read { reads -> with(reads) { request.at.explained(request.source, before) } }
                }
            requireNotNull(explained) { "There is no formula at this place." }
            ExplainFormulaResponse.createExplanation(
                problems =
                    explained.problems.map {
                        FormulaTextProblem(span = it.span.toSkir(), code = it.code, message = it.message, needsInput = it.needsInput)
                    },
                parts = explained.parts.map { (part, from) -> FormulaTextPart(span = part.span.toSkir(), type = part.type, from = from) },
                notes = explained.notes.map { FormulaTextNote(span = it.span.toSkir(), message = it.message, other = it.other) },
            )
        } catch (stale: StaleOperationObservation) {
            ExplainFormulaResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (changed: OperationCatalogChanged) {
            ExplainFormulaResponse.createCatalogChangedError(actualGeneration = changed.actual)
        } catch (invalid: IllegalArgumentException) {
            ExplainFormulaResponse.createInvalidError(diagnostics = listOf(invalid.diagnostic("invalid_explanation")))
        }

    private fun fix(request: PrepareInputFixesRequest): PrepareInputFixesResponse =
        try {
            require(request.source.length <= MAX_SOURCE) { "A formula is fixed up to $MAX_SOURCE characters." }
            request.at.resource.requireValid()
            val fixes =
                views.observeOver(request.generation, request.context.decodeWorkingContext()) { saved, view ->
                    view.inputFixes(request.at, request.source, saved.formulaAt(request.at))
                }
            requireNotNull(fixes) { "There is no formula at this place." }
            PrepareInputFixesResponse.createFixes(
                items =
                    fixes.map {
                        FormulaInputFix(name = it.name, asked = it.asked, waiting = it.waiting, text = it.text, edit = it.edit)
                    },
            )
        } catch (stale: StaleOperationObservation) {
            PrepareInputFixesResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (changed: OperationCatalogChanged) {
            PrepareInputFixesResponse.createCatalogChangedError(actualGeneration = changed.actual)
        } catch (invalid: IllegalArgumentException) {
            PrepareInputFixesResponse.createInvalidError(diagnostics = listOf(invalid.diagnostic("invalid_fix")))
        }

    private fun offer(request: OfferTypesRequest): OfferTypesResponse =
        try {
            request.at.resource.requireValid()
            val types =
                views.observeOver(request.generation, request.context.decodeWorkingContext()) { _, view ->
                    require(request.at.resource in view.resources) { "There is nothing at this place." }
                    view.read { reads -> with(reads) { request.at.offeredTypes() } }
                }
            OfferTypesResponse.createOffered(types = types)
        } catch (stale: StaleOperationObservation) {
            OfferTypesResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (changed: OperationCatalogChanged) {
            OfferTypesResponse.createCatalogChangedError(actualGeneration = changed.actual)
        } catch (invalid: IllegalArgumentException) {
            OfferTypesResponse.createInvalidError(diagnostics = listOf(invalid.diagnostic("invalid_offer")))
        }
}

/** What a caller reads about a request this refuses. */
internal fun IllegalArgumentException.diagnostic(code: String) =
    AuthoringDiagnostic(code = code, message = message ?: "The request is invalid.", resource = null, path = null)

private fun com.typewritermc.formula.check.FormulaCompletion.toSkir() =
    FormulaCompletion(
        label = label,
        kind = kind.toSkir(),
        detail = detail,
        insert = insert,
        replace = replace.toSkir(),
        about = about,
    )

private fun TextSpan.toSkir() = FormulaTextSpan(start = start, end = end)

private fun CompletionKind.toSkir(): FormulaCompletionKind =
    when (this) {
        CompletionKind.Local -> FormulaCompletionKind.LOCAL
        CompletionKind.Value -> FormulaCompletionKind.VALUE
        CompletionKind.Function -> FormulaCompletionKind.FUNCTION
        CompletionKind.Type -> FormulaCompletionKind.TYPE
        CompletionKind.Keyword -> FormulaCompletionKind.KEYWORD
    }

/** Far longer than any formula a creator writes, and short enough to check while they type. */
private const val MAX_SOURCE = 20_000
