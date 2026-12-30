package com.typewritermc.realm.operation

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.EditContext
import com.typewritermc.authoring.PlacementAnchor
import com.typewritermc.authoring.ResourceDraft
import com.typewritermc.authoring.ResourceDrafts
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.edit.AuthoringPlanRejected
import com.typewritermc.authoring.of
import com.typewritermc.checking.InputIdentity
import com.typewritermc.discovery.ProviderOrigin
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.operations.AuthoringGraphFacts
import com.typewritermc.operations.BoundResourceOperation
import com.typewritermc.operations.NeedsChoices
import com.typewritermc.operations.OperationIdentities
import com.typewritermc.operations.OperationInvocation
import com.typewritermc.operations.OperationPreparation
import com.typewritermc.operations.OperationReads
import com.typewritermc.operations.PreparationChoices
import com.typewritermc.operations.UnavailableAuthoredValue
import com.typewritermc.operations.UnfinishedOperationInput
import com.typewritermc.operations.requireAuthored
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.RealmGraphFacts
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.types.catalog.Fit
import com.typewritermc.types.catalog.fits
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toResourceIds
import com.typewritermc.types.toSkir
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.consequence.Consequence
import skirout.editor.v1.consequence.Recovery
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.operation.OperationAvailability
import skirout.editor.v1.operation.OperationCardinality
import skirout.editor.v1.operation.ResolvedResourceOperation
import skirout.editor.v1.operation.ResolvedResourceOperations
import skirout.editor.v1.resource_operations.AuthoringAction
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.resource_operations.DropCandidates
import skirout.editor.v1.resource_operations.InspectorExpansion
import skirout.editor.v1.resource_operations.InspectorSection
import skirout.editor.v1.resource_operations.PreparationChoice
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID
import com.typewritermc.types.ResourceId as AuthorResourceId

internal sealed interface OperationPreparationResult {
    data class Preview(
        val edit: PreparedEdit,
        val consequence: Consequence?,
        val selection: List<ResourceId>?,
    ) : OperationPreparationResult

    data class NeedsInput(
        val input: DataValue?,
        val choices: List<PreparationChoice>,
        val missing: List<ValuePath> = emptyList(),
    ) : OperationPreparationResult

    data class Invalid(
        val problems: List<ValueProblem>,
    ) : OperationPreparationResult

    data class Unavailable(
        val reason: String,
    ) : OperationPreparationResult

    data class Failed(
        val cause: Throwable,
    ) : OperationPreparationResult
}

internal class OperationCatalogChanged(
    val actual: CatalogGeneration,
) : IllegalStateException("The operation catalog changed")

internal class OperationResolutionFailure(
    val origin: ProviderOrigin,
    cause: Throwable,
) : IllegalStateException("Resource operation availability failed for ${origin.owner.localIdentity}", cause)

/**
 * Resolves operation availability and drop candidates, and prepares edits, against the panel confirmed saved
 * observation plus its overlay.
 *
 * The captured catalog and observation must still match before callbacks run. Preparation stages writes in
 * [WorkingViewEditContext] and returns an expectation bearing preview, input request, or failure. It never persists
 * the panel overlay or preview; committing the resulting edit goes through the authoring repository.
 */
internal class ResourceOperationRuntime(
    private val views: AuthoringViewStore,
    contributions: List<InspectorContribution> = listOf(configurationInspector, overrideInspector),
) {
    private val inspectors = InspectorContributions(contributions)

    fun inspect(
        subject: ResourceId,
        expectedCatalog: CatalogGeneration,
        working: WorkingObservation,
        expand: InspectorExpansion? = null,
    ): List<InspectorSection> =
        views.observe(expectedCatalog, working) { view ->
            inspectors.inspect(view, subject, expand)
        }

    fun resolve(
        invocation: OperationInvocation,
        expectedCatalog: CatalogGeneration,
        working: WorkingObservation,
    ): ResolvedResourceOperations =
        views.observe(expectedCatalog, working) { view ->
            val operations =
                invocation
                    .applicableIn(view, CapturedAuthoringReads(view))
                    .mapNotNull { operation ->
                        val reads = CapturedAuthoringReads(view)
                        val availability = operation.evaluate(invocation.targets, RealmOperationReads(reads), reads)
                        if (availability == OperationAvailability.HIDDEN) {
                            null
                        } else {
                            ResolvedResourceOperation(
                                definition = operation.definition,
                                availability = availability,
                                consequence = operation.consequenceIn(view, invocation.targets),
                            )
                        }
                    }.sortedWith(
                        compareBy(
                            { it.definition.presentation.group.kind.ordinal },
                            { it.definition.presentation.order },
                            { it.definition.capability.value },
                        ),
                    )
            ResolvedResourceOperations(operations = operations)
        }

    /**
     * Destinations each enabled operation with a drop field accepts for the dragged [invocation] targets, from its
     * declared candidates and accepts check. Preparation never runs; a list longer than [DROP_CANDIDATE_LIMIT] is
     * capped and marked incomplete.
     */
    fun resolveDropCandidates(
        invocation: OperationInvocation,
        expectedCatalog: CatalogGeneration,
        working: WorkingObservation,
    ): List<DropCandidates> =
        views.observe(expectedCatalog, working) { view ->
            invocation
                .applicableIn(view, CapturedAuthoringReads(view))
                .mapNotNull { operation ->
                    val field = operation.dropField ?: return@mapNotNull null
                    val captured = CapturedAuthoringReads(view)
                    val reads = RealmOperationReads(captured)
                    if (operation.evaluate(invocation.targets, reads, captured) != OperationAvailability.ENABLED) return@mapNotNull null
                    val destinations =
                        operation.guarded(captured) {
                            field
                                .acceptedCandidates(invocation.targets, reads)
                                .filterIsInstance<AuthorResourceId>()
                                .filterNot { it in invocation.targets }
                                .distinct()
                                .take(DROP_CANDIDATE_LIMIT + 1)
                                .toList()
                        }
                    DropCandidates(
                        operation = operation.definition.id,
                        destinations = destinations.take(DROP_CANDIDATE_LIMIT).toSkir(),
                        complete = destinations.size <= DROP_CANDIDATE_LIMIT,
                    )
                }
        }

    suspend fun prepareConfiguration(
        invocation: OperationInvocation,
        expectedCatalog: CatalogGeneration,
        working: WorkingObservation,
        action: AuthoringAction.Configuration,
    ): OperationPreparationResult =
        views.observe(expectedCatalog, working) { baseline ->
            require(invocation.targets.size == 1) { "A configuration edit requires one subject." }
            val edit = WorkingViewEditContext(baseline, invocation.invocationId)
            validateOrigin(invocation, baseline, edit.capturedReads)
            try {
                RuntimeOperationPreparation(invocation, PreparationChoices(), edit).configure(action.style, action.field, action.change)
                OperationPreparationResult.Preview(edit.finish(), null, null)
            } catch (rejected: AuthoringPlanRejected) {
                OperationPreparationResult.Invalid(rejected.problems)
            }
        }

    suspend fun prepare(
        invocation: OperationInvocation,
        expectedCatalog: CatalogGeneration,
        capability: CapabilityId,
        working: WorkingObservation,
        input: DataValue?,
        choices: PreparationChoices,
    ): OperationPreparationResult =
        views.observe(expectedCatalog, working) { baseline ->
            val edit = WorkingViewEditContext(baseline, invocation.invocationId)
            val operation = baseline.catalog.operations.requireAuthoring(capability)
            if (operation !in invocation.applicableIn(baseline, edit.capturedReads)) {
                return OperationPreparationResult.Unavailable("This operation does not apply to the captured selection")
            }
            val session = RuntimeOperationPreparation(invocation, choices, edit)
            when (val available = operation.evaluate(invocation.targets, session, edit.capturedReads)) {
                OperationAvailability.ENABLED -> Unit

                is OperationAvailability.DisabledWrapper -> return OperationPreparationResult.Unavailable(available.value)

                OperationAvailability.HIDDEN -> return OperationPreparationResult.Unavailable(
                    "This operation does not apply to the captured selection",
                )

                else -> error("Unknown operation availability.")
            }
            validateOrigin(invocation, baseline, edit.capturedReads)
            operation.input.schema?.let { schema ->
                when (val checked = schema.complete(input ?: DataValue.UNFILLED)) {
                    is CompletenessResult.Unfinished -> return OperationPreparationResult.NeedsInput(
                        input,
                        emptyList(),
                        checked.locations.map { it.path },
                    )

                    is CompletenessResult.Invalid -> return OperationPreparationResult.Invalid(checked.problems)

                    is CompletenessResult.Complete -> Unit
                }
            }
            try {
                operation.prepare(invocation.targets, input, session)
                OperationPreparationResult.Preview(
                    edit.finish(),
                    session.consequence ?: operation.consequenceIn(baseline, invocation.targets),
                    session.selection,
                )
            } catch (needed: NeedsChoices) {
                OperationPreparationResult.NeedsInput(input, needed.requests)
            } catch (unfinished: UnfinishedOperationInput) {
                OperationPreparationResult.NeedsInput(input, emptyList(), unfinished.paths)
            } catch (missing: UnavailableAuthoredValue) {
                OperationPreparationResult.Invalid(
                    missing.locations.map { ValueProblem(location = it, code = "required_authored_value_missing") },
                )
            } catch (rejected: AuthoringPlanRejected) {
                OperationPreparationResult.Invalid(rejected.problems)
            } catch (failure: Exception) {
                failure.rethrowExceptional()
                OperationPreparationResult.Failed(failure)
            }
        }

    /** Availability of this operation for [subjects]; a callback failure or incomplete read is a resolution failure. */
    private fun BoundResourceOperation.evaluate(
        subjects: List<AuthorResourceId>,
        reads: OperationReads,
        captured: CapturedAuthoringReads,
    ): OperationAvailability = guarded(captured) { availability(subjects, reads) }

    /**
     * What this operation leads to for [subjects]. It only informs, so its reads stay out of the preview: a text that
     * counts must not refuse an edit that is still right.
     */
    private fun BoundResourceOperation.consequenceIn(
        view: AuthoringView,
        subjects: List<AuthorResourceId>,
    ): Consequence? {
        val captured = CapturedAuthoringReads(view)
        return guarded(captured) { consequence(subjects, RealmOperationReads(captured)) }
    }

    private fun validateOrigin(
        invocation: OperationInvocation,
        baseline: AuthoringView,
        reads: CapturedAuthoringReads,
    ) {
        // An origin occurrence is the link as the editor showed it: its slot, and its relation at each end in the
        // direction it runs there, decide whether it is still that link.
        val relations = RelationReads(reads)
        invocation.origin.occurrences.forEach { occurrence ->
            require(baseline.links[occurrence.id] == occurrence) { "The captured resource occurrence changed" }
            relations.observe(occurrence)
        }
    }
}

/** The catalog operations whose targets cover the whole selection; the targets' existence and types are recorded as read. */
internal fun OperationInvocation.applicableIn(
    view: AuthoringView,
    reads: CapturedAuthoringReads,
): List<BoundResourceOperation> {
    val ids = targets.toSkir()
    val records = ids.map { id -> requireNotNull(view.resources[id]) { "The operation target is unavailable" } }
    ids.forEach { id ->
        reads.observeInput(InputIdentity.Existence(id))
        reads.observeInput(InputIdentity.Form(ValueLocation.of(id)))
    }
    return view.catalog.operations.operations
        .filter { it.covers(records, view) }
}

/** Runs [body] for this operation and checks its reads; a failure or incomplete read is a resolution failure. */
internal fun <T> BoundResourceOperation.guarded(
    captured: CapturedAuthoringReads,
    body: () -> T,
): T =
    try {
        body().also {
            val health = captured.health()
            check(health.failures.isEmpty() && health.incomplete.isEmpty()) {
                "Operation reads did not produce complete evidence: $health"
            }
        }
    } catch (failure: Exception) {
        failure.rethrowExceptional()
        throw OperationResolutionFailure(origin, failure)
    }

private fun BoundResourceOperation.covers(
    records: List<AuthoringRecord>,
    view: AuthoringView,
): Boolean {
    val count =
        when (definition.targets.cardinality) {
            OperationCardinality.SINGLE -> records.size == 1
            OperationCardinality.SELECTION -> records.isNotEmpty()
            else -> false
        }
    return count &&
        records.all { view.catalog.checked.fits(it.configuration, target, owner = null) == Fit.YES }
}

/** The most destinations one operation offers for a drag; longer lists are capped and marked incomplete. */
internal const val DROP_CANDIDATE_LIMIT = 200

/** Operation reads of one captured graph without edits: authored reads and graph facts. */
internal class RealmOperationReads(
    private val captured: CapturedAuthoringReads,
) : OperationReads,
    AuthoredReads by captured,
    AuthoringGraphFacts by RealmGraphFacts(RelationReads(captured)) {
    override fun resourceDraft(id: AuthorResourceId): ResourceDraft = captured.resourceDraft(id.toSkir())
}

/** One preparation attempt: authored reads, graph facts and edits, all staged into [edit]. */
internal class RuntimeOperationPreparation(
    override val invocation: OperationInvocation,
    override val choices: PreparationChoices,
    private val edit: WorkingViewEditContext,
    private val relations: RelationReads = RelationReads(edit.capturedReads),
) : OperationPreparation,
    EditContext by edit,
    AuthoringGraphFacts by RealmGraphFacts(relations) {
    suspend fun configure(
        style: NamedTypeUse,
        field: ValuePath,
        action: ConfigurationChange,
    ) = ConfigurationPreparation(edit, identities, invocation.targets.single().toSkir(), style, field).prepare(action)

    private val relationEdits = OperationRelationPreparation(relations)
    private val layouts = OperationLayoutPreparation(relations)
    private val cloner = OperationClonePreparation(relations, relationEdits, layouts)

    /** What this very edit leads to, when only the preparation can say that. */
    var consequence: Consequence? = null
        private set

    override val identities: OperationIdentities =
        object : OperationIdentities {
            override fun resource(key: String) = AuthorResourceId(identity("resource", key))

            override fun item(key: String) = ItemId(value = identity("item", key))

            private fun identity(
                kind: String,
                key: String,
            ) = UUID.nameUUIDFromBytes("${invocation.invocationId}:$kind:$key".toByteArray()).toString()
        }

    var selection: List<ResourceId>? = null
        private set

    override fun resourceDraft(id: AuthorResourceId): ResourceDraft = edit.capturedReads.resourceDraft(id.toSkir())

    override fun selectAfterStaging(ids: List<AuthorResourceId>) {
        val selected = ids.toSkir()
        require(selected.all { it in edit.session.resources }) { "The result selection contains an absent resource" }
        selection = selected.distinct()
    }

    override suspend fun delete(ids: List<AuthorResourceId>) = edit.deleteAll(ids.toSkir())

    override suspend fun duplicate(roots: List<AuthorResourceId>): List<AuthorResourceId> =
        cloner.duplicateOwned(roots.toSkir()).toResourceIds()

    override suspend fun move(
        ids: List<AuthorResourceId>,
        destination: AuthorResourceId,
        anchor: PlacementAnchor?,
    ) {
        val moved = relationEdits.move(ids.toSkir(), destination.toSkir())
        with(layouts) { moved.placeIn(destination.toSkir(), anchor) }
    }

    override suspend fun link(
        ids: List<AuthorResourceId>,
        target: AuthorResourceId,
    ) = relationEdits.link(ids.toSkir(), target.toSkir())

    override suspend fun unlink(
        ids: List<AuthorResourceId>,
        target: AuthorResourceId,
    ) = relationEdits.unlink(ids.toSkir(), target.toSkir())

    override suspend fun turnIntoBook(
        ids: List<AuthorResourceId>,
        title: String,
        use: TypeDefinitionId,
        name: String,
    ): AuthorResourceId {
        val selected = ids.toSkir()
        val from = requireNotNull(selected.map(relations::bookOf).distinct().singleOrNull()) { "Select entries of one book." }
        val made =
            OperationBookPreparation(
                this,
                relations,
                relationEdits,
                BookSelection(relations, from, selected),
                use,
                BookNames(title, use = name),
            ).turn()
        consequence =
            Consequence(
                outcome = null,
                recovery = Recovery.UNDO,
                readFirst = ExpressionNode.LiteralWrapper(DataValue.StringValueWrapper(made.told)),
            )
        return made.use.toResourceId()
    }
}

/** [id] bound as a draft of any resource; an unreadable binding fails the read. */
private fun CapturedAuthoringReads.resourceDraft(id: ResourceId): ResourceDraft = ResourceDrafts.bind(requireAuthored(resourceBinding(id)))
