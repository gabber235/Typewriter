package com.typewritermc.realm.testing

import com.typewritermc.authoring.payload
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.values.formulaSites
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.realm.operation.ResourceOperationRuntime
import com.typewritermc.realm.routes.FormulaRoutes
import com.typewritermc.realm.routes.ResourceOperationRoutes
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.named
import com.typewritermc.types.record
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.capability.InvocationId
import skirout.editor.v1.formula.CompleteFormulaRequest
import skirout.editor.v1.formula.CompleteFormulaResponse
import skirout.editor.v1.formula.DisplayFormulaRequest
import skirout.editor.v1.formula.DisplayFormulaResponse
import skirout.editor.v1.formula.ExplainFormulaRequest
import skirout.editor.v1.formula.ExplainFormulaResponse
import skirout.editor.v1.formula.FormulaCompletionKind
import skirout.editor.v1.resource_operations.OperationInvocation
import skirout.editor.v1.resource_operations.OperationOrigin
import skirout.editor.v1.resource_operations.OperationResourceUpsert
import skirout.editor.v1.resource_operations.OperationWorkingContext
import skirout.editor.v1.resource_operations.OperationWorkingOverlay
import skirout.editor.v1.resource_operations.ResolveDropCandidatesRequest
import skirout.editor.v1.resource_operations.ResolveDropCandidatesResult
import skirout.editor.v1.resource_operations.ResolveResourceOperationsRequest
import skirout.editor.v1.resource_operations.ResolveResourceOperationsResult
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * An answer of the Realm and each question it answered that way. The questions leave out the catalog and the working
 * context, which are those of the saved content.
 */
class PanelAnswer<Q, A>(
    val answer: A,
    val questions: List<Q>,
)

/** What the Realm answered to the questions a panel asks while a creator works in the saved content. */
class PanelAnswers(
    val completions: List<PanelAnswer<CompleteFormulaRequest, CompleteFormulaResponse>>,
    val displays: List<PanelAnswer<DisplayFormulaRequest, DisplayFormulaResponse>>,
    val explanations: List<PanelAnswer<ExplainFormulaRequest, ExplainFormulaResponse>>,
    val operations: List<PanelAnswer<ResolveResourceOperationsRequest, ResolveResourceOperationsResult>>,
    val drops: List<PanelAnswer<ResolveDropCandidatesRequest, ResolveDropCandidatesResult>>,
)

/**
 * Asks this Realm what a panel asks of each saved resource: what every formula in it reads as and means, what can be
 * written where a formula starts and after the dot of each value offered there, which operations it takes, and where it
 * can be dropped. A field that holds a plain value is also asked as the formula a creator can turn it into.
 */
fun RealmFixture.panelAnswers(): PanelAnswers = PanelInterview(this).answers()

private class PanelInterview(
    private val realm: RealmFixture,
) {
    private val address = RealmRouteScope("organization", "realm")
    private val formulas = FormulaRoutes(realm.views, address)
    private val operations = ResourceOperationRoutes(ResourceOperationRuntime(realm.views), address)
    private val generation: CatalogGeneration = realm.views.read { it.catalog.generation }
    private val observation = AuthoringObservationId(value = realm.views.read { it.observationId })
    private val completions = Answers<CompleteFormulaRequest, CompleteFormulaResponse>()
    private val displays = Answers<DisplayFormulaRequest, DisplayFormulaResponse>()
    private val explanations = Answers<ExplainFormulaRequest, ExplainFormulaResponse>()

    fun answers(): PanelAnswers {
        val resolved = Answers<ResolveResourceOperationsRequest, ResolveResourceOperationsResult>()
        val drops = Answers<ResolveDropCandidatesRequest, ResolveDropCandidatesResult>()
        realm.resources.forEach { (id, record) ->
            val invocation = invocation(id)
            val asked = ResolveResourceOperationsRequest.partial(invocation = invocation.withoutCatalog())
            resolved[asked] =
                operations
                    .resolve(ResolveResourceOperationsRequest(invocation = invocation, context = context()))
                    .also { check(it is ResolveResourceOperationsResult.ResolvedWrapper) { "No operations for $id: $it" } }
            val dragged = ResolveDropCandidatesRequest.partial(invocation = invocation.withoutCatalog())
            drops[dragged] =
                operations
                    .resolveDropCandidates(ResolveDropCandidatesRequest(invocation = invocation, context = context()))
                    .also { check(it is ResolveDropCandidatesResult.ResolvedWrapper) { "No drop places for $id: $it" } }
            record.sites(id).forEach(::read)
            val computed = record.copy(fields = record.fields.map { it.copy(value = it.value.computed()) })
            computed.sites(id).forEach { write(it, context(id to computed)) }
        }
        return PanelAnswers(completions.all, displays.all, explanations.all, resolved.all, drops.all)
    }

    private fun AuthoringRecord.sites(id: ResourceId): List<ValueLocation> =
        realm.views.read { view -> formulaSites(id, view.catalog.checked).map { it.at } }

    /** What the saved formula at [at] reads as, and what that text means. */
    private fun read(at: ValueLocation) {
        val display = formulas.display(DisplayFormulaRequest(generation = generation, context = context(), at = at))
        check(display is DisplayFormulaResponse.DisplayWrapper) { "The formula at $at is not displayed: $display" }
        displays[DisplayFormulaRequest.partial(at = at)] = display
        val source = display.value.text
        explanations[ExplainFormulaRequest.partial(at = at, source = source)] =
            formulas
                .explain(ExplainFormulaRequest(generation = generation, context = context(), at = at, source = source))
                .also { check(it is ExplainFormulaResponse.ExplanationWrapper) { "The formula at $at is not explained: $it" } }
    }

    /** What can be written at [at] where a formula starts, and after each value it offers, [depth] reads deep. */
    private fun write(
        at: ValueLocation,
        context: OperationWorkingContext,
        receiver: String = "",
        depth: Int = 2,
    ) {
        val answer =
            formulas.complete(
                CompleteFormulaRequest(generation = generation, context = context, at = at, source = receiver, caret = receiver.length),
            )
        check(answer is CompleteFormulaResponse.CompletionsWrapper) { "Nothing completes $receiver at $at: $answer" }
        completions[CompleteFormulaRequest.partial(at = at, source = receiver, caret = receiver.length)] = answer
        if (depth == 0) return
        answer.value.items
            .filter { it.kind == FormulaCompletionKind.VALUE || it.kind == FormulaCompletionKind.LOCAL }
            .forEach { write(at, context, "$receiver${it.insert}.", depth - 1) }
    }

    private fun invocation(target: ResourceId) =
        OperationInvocation(
            invocationId = InvocationId(value = "panel"),
            catalog = generation,
            targets = listOf(target),
            origin = OperationOrigin(container = null, occurrences = emptyList()),
        )

    private fun OperationInvocation.withoutCatalog() = OperationInvocation.partial(targets = targets)

    private fun context(vararg edited: Pair<ResourceId, AuthoringRecord>) =
        OperationWorkingContext(
            confirmedObservation = observation,
            overlay =
                OperationWorkingOverlay(
                    upserts = edited.map { (id, record) -> OperationResourceUpsert(resource = id, content = record) },
                    removals = emptyList(),
                ),
        )
}

/** Answers by what was answered, so a hundred fields that read the same hold it once. */
private class Answers<Q, A> {
    private val questions = linkedMapOf<A, MutableList<Q>>()

    val all get() = questions.map { (answer, asked) -> PanelAnswer(answer, asked) }

    operator fun set(
        question: Q,
        answer: A,
    ) {
        questions.getOrPut(answer) { mutableListOf() } += question
    }
}

/** This value with an empty formula in every variable that holds a plain value. */
private fun DataValue.computed(): DataValue =
    when (this) {
        is DataValue.NamedWrapper -> {
            if (value.actualType.definition == VarValueDefinition.id) {
                DataValue.named(
                    NamedTypeUse(definition = VarComputedDefinition.id, arguments = value.actualType.arguments),
                    DataValue.record(
                        "formula" to DataValue.named(FORMULA_USE, DataValue.record("source" to DataValue.StringValueWrapper(""))),
                    ),
                )
            } else {
                DataValue.named(value.actualType, value.payload.computed())
            }
        }

        is DataValue.RecordWrapper -> {
            DataValue.record(value.fields.associate { it.name to it.value.computed() })
        }

        is DataValue.ListValueWrapper -> {
            DataValue.ListValueWrapper(value.copy(items = value.items.map { it.copy(value = it.value.computed()) }))
        }

        else -> {
            this
        }
    }
