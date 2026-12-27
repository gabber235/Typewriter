package com.typewritermc.realm.routes

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.boundPaths
import com.typewritermc.authoring.edit.digest
import com.typewritermc.authoring.requireValid
import com.typewritermc.identity.PrincipalId
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringEditCommit
import com.typewritermc.protocol.transport.generated.authoringEditUndo
import com.typewritermc.protocol.transport.generated.authoringFieldCommit
import com.typewritermc.protocol.transport.generated.authoringHistoryQuery
import com.typewritermc.protocol.transport.generated.authoringServiceEditCommit
import com.typewritermc.protocol.transport.generated.authoringServiceEditUndo
import com.typewritermc.protocol.transport.generated.authoringServiceSubmissionQuery
import com.typewritermc.protocol.transport.generated.authoringStateQuery
import com.typewritermc.protocol.transport.generated.authoringSubmissionQuery
import com.typewritermc.protocol.transport.generated.authoringTypeCommit
import com.typewritermc.protocol.transport.generated.authoringTypePreview
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.counting
import com.typewritermc.realm.authoring.savedState
import com.typewritermc.realm.edit.AuthoringRepository
import com.typewritermc.realm.edit.EditAttempt
import com.typewritermc.realm.edit.FieldEditAuthority
import com.typewritermc.realm.edit.invalidRequest
import com.typewritermc.realm.operation.DefaultTypeArgumentOperations
import com.typewritermc.realm.operation.TypeArgumentOperations
import com.typewritermc.realm.operation.requireValid
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutesBuilder
import com.typewritermc.types.catalog.of
import com.typewritermc.types.requirePortable
import com.typewritermc.types.requireValid
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitFieldEditRequest
import skirout.editor.v1.authoring.CommitFieldEditResponse
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.PreviewTypeArgumentChangeRequest
import skirout.editor.v1.authoring.PreviewTypeArgumentChangeResponse
import skirout.editor.v1.authoring.QueryAuthoringHistoryRequest
import skirout.editor.v1.authoring.QueryAuthoringHistoryResponse
import skirout.editor.v1.authoring.QueryAuthoringStateRequest
import skirout.editor.v1.authoring.QueryAuthoringStateResponse
import skirout.editor.v1.authoring.QueryAuthoringSubmissionRequest
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.UndoAuthoringCommitRequest
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.diagnostic.DeclarationDiagnostic
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.resource_id.ResourceId
import skirout.editor.v1.authoring.CatalogChanged as SkirCatalogChanged
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/**
 * Exposes saved snapshot queries, prepared edit commit and undo, commit history, and type argument previews.
 *
 * A state query answers with one retained view and its confirmed observation identity. Commit refuses a prepared edit
 * that breaks a rule every edit must keep, naming the rule, and delegates admission of every other edit to the
 * repository; preview and preparation return proposed edits without changing saved resources. Finding
 * freshness is evaluated against the returned baseline.
 */
internal class AuthoringRoutes(
    private val repository: AuthoringRepository,
    private val views: AuthoringViewStore,
    private val findings: () -> List<FindingSet>,
    private val fieldEdits: FieldEditAuthority,
    private val typeArguments: TypeArgumentOperations = DefaultTypeArgumentOperations(views),
    private val address: RealmRouteScope,
) {
    fun register(builder: CommunicatorRoutesBuilder) =
        with(builder) {
            unary(address.authoringStateQuery) { call -> query(call.request) }
            unary(address.authoringEditCommit) { call -> commit(user(call.address.userId), call.request) }
            unary(address.authoringServiceEditCommit) { call -> commit(service(call.address.serviceId), call.request) }
            unary(address.authoringFieldCommit) { call -> commitField(call.address.serviceId, call.request) }
            unary(address.authoringEditUndo) { call -> undo(user(call.address.userId), call.request) }
            unary(address.authoringServiceEditUndo) { call -> undo(service(call.address.serviceId), call.request) }
            unary(address.authoringSubmissionQuery) { call -> submission(user(call.address.userId), call.request) }
            unary(address.authoringServiceSubmissionQuery) { call -> submission(service(call.address.serviceId), call.request) }
            unary(address.authoringHistoryQuery) { call -> history(call.request) }
            unary(address.authoringTypePreview) { call -> preview(call.request) }
            unary(address.authoringTypeCommit) { call -> typeArguments.prepare(call.request.requireValid()) }
        }

    /** The broker binds the id in the subject to the caller's own credentials, so these are verified callers. */
    private fun user(id: String) = SkirPrincipalId(kind = PrincipalId.USER, id = id)

    private fun service(id: String) = SkirPrincipalId(kind = PrincipalId.SERVICE, id = id)

    private suspend fun commit(
        caller: SkirPrincipalId,
        request: CommitPreparedEditRequest,
    ): CommitPreparedEditResponse {
        val edit =
            try {
                request.edit.requireValid()
            } catch (invalid: IllegalArgumentException) {
                return CommitPreparedEditResponse.InvalidErrorWrapper(
                    invalidRequest("invalid_edit", invalid.message ?: "The prepared edit is invalid."),
                )
            }
        val attempt =
            try {
                attempt(caller, request.submission, request.digest())
            } catch (invalid: IllegalArgumentException) {
                return CommitPreparedEditResponse.InvalidErrorWrapper(invalidSubmission(invalid))
            }
        return repository.commit(edit, attempt)
    }

    /** Once [host] is the one that runs this realm, it speaks for the user its panel engine proved. */
    private suspend fun commitField(
        host: String,
        request: CommitFieldEditRequest,
    ): CommitFieldEditResponse {
        fieldEdits.refusalOf(host)?.let { return CommitFieldEditResponse.ForbiddenErrorWrapper(it) }
        val valid =
            try {
                request.requireValid()
            } catch (invalid: IllegalArgumentException) {
                return CommitFieldEditResponse.InvalidErrorWrapper(
                    invalidRequest("invalid_edit", invalid.message ?: "The filled field is invalid."),
                )
            }
        val attempt =
            try {
                EditAttempt.filling(service(host), valid)
            } catch (invalid: IllegalArgumentException) {
                return CommitFieldEditResponse.InvalidErrorWrapper(invalidSubmission(invalid))
            }
        return repository.commitField(valid, attempt, fieldEdits.standing(valid.user, valid.engine))
    }

    private suspend fun undo(
        caller: SkirPrincipalId,
        request: UndoAuthoringCommitRequest,
    ): UndoAuthoringCommitResponse {
        val attempt =
            try {
                attempt(caller, request.submission, request.digest())
            } catch (invalid: IllegalArgumentException) {
                return UndoAuthoringCommitResponse.InvalidErrorWrapper(invalidSubmission(invalid))
            }
        return repository.undo(request.commit, attempt)
    }

    private suspend fun submission(
        caller: SkirPrincipalId,
        request: QueryAuthoringSubmissionRequest,
    ): QueryAuthoringSubmissionResponse {
        val key =
            try {
                SubmissionKey(request.key)
            } catch (invalid: IllegalArgumentException) {
                return QueryAuthoringSubmissionResponse.InvalidErrorWrapper(invalidSubmission(invalid))
            }
        return repository.submission(caller, key, request.window, request.request)
    }

    private fun attempt(
        caller: SkirPrincipalId,
        submission: EditSubmission,
        request: String,
    ): EditAttempt {
        submission.reply.requireKnown()
        return EditAttempt.of(caller, submission, request)
    }

    private fun invalidSubmission(invalid: IllegalArgumentException) =
        invalidRequest("invalid_submission", invalid.message ?: "The submission is invalid.")

    private suspend fun history(request: QueryAuthoringHistoryRequest): QueryAuthoringHistoryResponse {
        if (request.limit !in 1..HISTORY_PAGE) {
            return QueryAuthoringHistoryResponse.InvalidErrorWrapper(
                invalidRequest("invalid_limit", "A history page holds 1 to $HISTORY_PAGE commits."),
            )
        }
        return QueryAuthoringHistoryResponse.CommitsWrapper(repository.history(request.before, request.limit))
    }

    private suspend fun query(request: QueryAuthoringStateRequest): QueryAuthoringStateResponse {
        request.scope.requireKnown()
        // Read before the view: a window older than the state it comes with is only more careful.
        val window = repository.window
        val lease = views.capture()
        lease.use { snapshot ->
            val root = snapshot.root
            if (root.catalog.generation.value != request.generation.value) {
                return QueryAuthoringStateResponse.CatalogChangedErrorWrapper(
                    SkirCatalogChanged(actualGeneration = root.catalog.generation),
                )
            }
            val state = views.counting(GraphOperation.STATE_REPLY) { work -> root.savedState(findings, request.scope, window, work) }
            return QueryAuthoringStateResponse.StateWrapper(state)
        }
    }

    private fun preview(request: PreviewTypeArgumentChangeRequest): PreviewTypeArgumentChangeResponse {
        val requested = request.requested.requireValid()
        val requestedCatalog = request.catalog
        val lease = views.capture()
        lease.use { snapshot ->
            if (snapshot.root.catalog.generation != requestedCatalog) {
                return PreviewTypeArgumentChangeResponse.InvalidArgumentsErrorWrapper(
                    listOf(DeclarationDiagnostic.of(requested.definition, "catalog_changed")),
                )
            }
            return typeArguments.preview(request.resource.requireValid(), requested, snapshot)
        }
    }
}

private fun CommitFieldEditRequest.requireValid(): CommitFieldEditRequest =
    copy(
        ask =
            ask.copy(
                basis =
                    ask.basis.copy(
                        catalog = ask.basis.catalog.requireValid(),
                        expectations = ask.basis.expectations.map { it.requireValid() },
                    ),
                event =
                    ask.event.requirePortable().also {
                        require(it.boundPaths().size == 1) { "The event of a filled field names exactly one field." }
                    },
            ),
        value = value.requirePortable(),
    )

private fun AuthoringScope.requireKnown() =
    require(this == AuthoringScope.WHOLE || this is AuthoringScope.ResourcesWrapper) { "The scope is unknown to this realm." }

/** The most commits one history reply holds. */
private const val HISTORY_PAGE = 100
