package com.typewritermc.engine.authoring

import com.typewritermc.authoring.AuthoringUnavailable
import com.typewritermc.authoring.EditBaseline
import com.typewritermc.authoring.EditContext
import com.typewritermc.authoring.EditOutcome
import com.typewritermc.authoring.EditReads
import com.typewritermc.authoring.PendingEdit
import com.typewritermc.authoring.RealmAuthoring
import com.typewritermc.authoring.SavedState
import com.typewritermc.authoring.SubmissionFate
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringPlanRejected
import com.typewritermc.authoring.edit.ClientCatalog
import com.typewritermc.authoring.edit.ScopedBaseline
import com.typewritermc.authoring.edit.ScopedEditContext
import com.typewritermc.authoring.edit.ScopedReads
import com.typewritermc.authoring.edit.digest
import com.typewritermc.identity.PrincipalId
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.authoringChanged
import com.typewritermc.protocol.transport.generated.authoringServiceEditCommit
import com.typewritermc.protocol.transport.generated.authoringServiceSubmissionQuery
import com.typewritermc.protocol.transport.generated.authoringStateQuery
import com.typewritermc.protocol.transport.generated.editorCatalogFetch
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.types.NativeBindingRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringStateRequest
import skirout.editor.v1.authoring.QueryAuthoringStateResponse
import skirout.editor.v1.authoring.QueryAuthoringSubmissionRequest
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.catalog.CatalogFetchRequest
import skirout.editor.v1.catalog.CatalogFetchResult
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/** One messaging session with the realm's organization. */
data class AuthoringConnection(
    val organizationId: String,
    val communicator: Communicator,
)

/** How long a followed state counts as fresh without a new answer, and how soon a failed refresh is tried again. */
data class AuthoringTimings(
    val refresh: Duration = 20.seconds,
    val retry: Duration = 1.seconds,
)

/**
 * Edits the saved authoring of [realmId] over messaging, as the service [serviceId].
 *
 * Readers of the same resources share one request while it is on its way, and followers of the same resources share one
 * observation. That shared work runs in [scope], and its last reader or follower ends it, so nothing is kept for
 * resources nobody asks for.
 */
class RoutedAuthoring(
    private val connections: StateFlow<AuthoringConnection?>,
    private val realmId: String,
    private val serviceId: String,
    private val bindings: NativeBindingRegistry,
    scope: CoroutineScope,
    private val timings: AuthoringTimings = AuthoringTimings(),
) : RealmAuthoring {
    /** The catalog of the generation the last read was made on. */
    @Volatile
    private var catalog: ClientCatalog? = null

    private val states = JoinedRequests<Pair<AuthoringConnection, Set<ResourceId>>, Snapshot>(scope)
    private val catalogs = JoinedRequests<AuthoringConnection, ClientCatalog>(scope)
    private val followed = SharedStates(scope, ::observe)

    override suspend fun read(resources: Set<ResourceId>): EditBaseline {
        val connection = connections.value ?: throw AuthoringUnavailable("The realm is not connected.")
        return snapshot(connection, resources.toSet()).baseline
    }

    override fun follow(resources: Set<ResourceId>): Flow<SavedState> = followed.follow(resources.toSet())

    private suspend fun observe(
        resources: Set<ResourceId>,
        emit: suspend (SavedState) -> Unit,
    ) {
        var last: Snapshot? = null
        connections.collectLatest { connection ->
            if (connection == null) {
                last?.let { emit(SavedState(it.baseline, fresh = false)) }
            } else {
                while (currentCoroutineContext().isActive) {
                    hinted(connection) { hints ->
                        val next = refreshed(connection, resources, last)
                        last = next ?: last
                        last?.let { emit(SavedState(it.baseline, fresh = next != null)) }
                        // A hint that came while the state was read is still waiting here, so it reads again.
                        pause(if (next == null) timings.retry else timings.refresh, hints)
                    }
                }
            }
        }
    }

    override suspend fun <R> edit(
        reads: EditReads,
        initiatedBy: PrincipalId?,
        participants: List<PrincipalId>,
        block: suspend context(EditContext) () -> R,
    ): EditOutcome<R> {
        require(reads is ScopedReads) { "An edit needs the reads of a baseline this authoring gave." }
        val submission = SubmissionKey(UUID.randomUUID().toString())
        val edit = ScopedEditContext(reads, submission.value)
        val result: R
        val prepared: PreparedEdit
        try {
            result = context(edit) { block() }
            prepared = edit.finish()
        } catch (rejected: AuthoringPlanRejected) {
            return EditOutcome.Refused("The edit does not fit what is saved.", problems = rejected.problems)
        }
        val request =
            CommitPreparedEditRequest(
                edit = prepared,
                submission =
                    EditSubmission(
                        key = submission.value,
                        window = reads.baseline.window,
                        initiatedBy = initiatedBy?.toSkir(),
                        participants = participants.map { it.toSkir() },
                        reply = AuthoringScope.ResourcesWrapper(emptyList()),
                    ),
            )
        if (connections.value == null) return EditOutcome.Refused("The realm is not connected.")
        return Submitted(submission, request, result).settle()
    }

    /** One submission, frozen: every send carries the same request. */
    private inner class Submitted<R>(
        override val submission: SubmissionKey,
        private val request: CommitPreparedEditRequest,
        private val result: R,
    ) : PendingEdit<R> {
        /** Sends the edit, and after a lost reply asks for it by key before it sends it once more. */
        suspend fun settle(): EditOutcome<R> {
            val first = send()
            if (first !is EditOutcome.Unknown) return first
            return when (val fate = find()) {
                is SubmissionFate.Committed -> EditOutcome.Committed(result, fate.commit)
                SubmissionFate.NotCommitted -> resend()
                SubmissionFate.Unknown -> first
            }
        }

        override suspend fun find(): SubmissionFate {
            val connection = connections.value ?: return SubmissionFate.Unknown
            val query =
                QueryAuthoringSubmissionRequest(
                    key = request.submission.key,
                    window = request.submission.window,
                    request = request.digest(),
                )
            val scope = connection.service()
            return when (val answer = connection.communicator.request(scope.authoringServiceSubmissionQuery, scope, query)) {
                is CommunicationResult.Failure -> {
                    SubmissionFate.Unknown
                }

                is CommunicationResult.Success -> {
                    when (val fate = answer.value) {
                        is QueryAuthoringSubmissionResponse.CommittedWrapper -> SubmissionFate.Committed(fate.value.id.value)
                        QueryAuthoringSubmissionResponse.NOT_COMMITTED -> SubmissionFate.NotCommitted
                        else -> SubmissionFate.Unknown
                    }
                }
            }
        }

        override suspend fun resend(): EditOutcome<R> {
            val sent = send()
            if (sent !is EditOutcome.Unknown) return sent
            val fate = find()
            return if (fate is SubmissionFate.Committed) EditOutcome.Committed(result, fate.commit) else sent
        }

        private suspend fun send(): EditOutcome<R> {
            val connection = connections.value ?: return EditOutcome.Unknown(this)
            val scope = connection.service()
            val answer = connection.communicator.request(scope.authoringServiceEditCommit, scope, request)
            // A read that started before this edit may answer without it, so nobody joins one after it.
            states.outdate()
            return when (answer) {
                is CommunicationResult.Failure -> EditOutcome.Unknown(this)
                is CommunicationResult.Success -> answer.value.outcome()
            }
        }

        private fun CommitPreparedEditResponse.outcome(): EditOutcome<R> =
            when (this) {
                is CommitPreparedEditResponse.CommittedWrapper -> {
                    EditOutcome.Committed(result, value.commit.value)
                }

                is CommitPreparedEditResponse.ConflictErrorWrapper -> {
                    EditOutcome.Refused("Someone else changed what this edit relied on.", conflicts = value)
                }

                is CommitPreparedEditResponse.RejectedErrorWrapper -> {
                    EditOutcome.Refused("The realm refused the edit.", problems = value)
                }

                is CommitPreparedEditResponse.CatalogChangedErrorWrapper -> {
                    EditOutcome.Refused("The types of the realm changed since the state this edit was made on.")
                }

                is CommitPreparedEditResponse.InvalidErrorWrapper -> {
                    EditOutcome.Refused(value.diagnostics.joinToString { it.message })
                }

                CommitPreparedEditResponse.FORBIDDEN_ERROR -> {
                    EditOutcome.Refused("This service may not make the edit in that name.")
                }

                // An internal failure can follow the durable commit, so it proves nothing.
                else -> {
                    EditOutcome.Unknown(this@Submitted)
                }
            }
    }

    /**
     * Repeats [block] while subscribed to the realm's change hints. Subscribing comes first, so no change falls between.
     * When the subscription is refused, [block] runs once without hints and the next call subscribes again.
     */
    private suspend fun hinted(
        connection: AuthoringConnection,
        block: suspend (Channel<Unit>) -> Unit,
    ) = coroutineScope {
        val hints = Channel<Unit>(Channel.CONFLATED)
        val address = connection.realm()
        val router =
            connection.communicator.createRouter(
                communicatorRoutes {
                    event(address.authoringChanged) {
                        states.outdate()
                        hints.trySend(Unit)
                    }
                },
                this,
            )
        try {
            val subscribed = router.start() is RouterResult.Success
            // A read that started before the subscription can miss a change that no hint will name.
            states.outdate()
            do block(hints) while (subscribed)
        } finally {
            withContext(NonCancellable) { router.stop() }
        }
    }

    /** The state now, or null when the realm does not give it. An unchanged state keeps the baseline of [last]. */
    private suspend fun refreshed(
        connection: AuthoringConnection,
        resources: Set<ResourceId>,
        last: Snapshot?,
    ): Snapshot? {
        val next =
            try {
                snapshot(connection, resources)
            } catch (_: AuthoringUnavailable) {
                // The follower hears this as a state that is no longer fresh.
                return null
            }
        return if (next.observation == last?.observation) last else next
    }

    private suspend fun snapshot(
        connection: AuthoringConnection,
        resources: Set<ResourceId>,
    ): Snapshot = states.join(connection to resources) { query(connection, resources) }

    /** Reads the scope with the catalog it was saved under. The realm names its generation when it moved on. */
    private suspend fun query(
        connection: AuthoringConnection,
        resources: Set<ResourceId>,
    ): Snapshot {
        var known = catalog ?: fetchCatalog(connection)
        repeat(STATE_QUERIES) {
            when (val answer = state(connection, known.generation, resources)) {
                is QueryAuthoringStateResponse.StateWrapper -> return Snapshot(answer.value, known)
                is QueryAuthoringStateResponse.CatalogChangedErrorWrapper -> known = catalogOf(answer.value.actualGeneration, connection)
                else -> throw AuthoringUnavailable("The realm could not read its saved authoring.")
            }
        }
        throw AuthoringUnavailable("The realm kept changing its catalog while its saved authoring was read.")
    }

    private suspend fun state(
        connection: AuthoringConnection,
        generation: CatalogGeneration,
        resources: Set<ResourceId>,
    ): QueryAuthoringStateResponse {
        val address = connection.realm()
        val request = QueryAuthoringStateRequest(generation = generation, scope = AuthoringScope.ResourcesWrapper(resources.toList()))
        return connection.communicator.request(address.authoringStateQuery, address, request).answered()
    }

    /** The catalog of [generation] when another read already fetched it, and otherwise the one the realm has now. */
    private suspend fun catalogOf(
        generation: CatalogGeneration,
        connection: AuthoringConnection,
    ): ClientCatalog = catalog?.takeIf { it.generation == generation } ?: fetchCatalog(connection)

    private suspend fun fetchCatalog(connection: AuthoringConnection): ClientCatalog =
        catalogs.join(connection) { requestCatalog(connection) }

    private suspend fun requestCatalog(connection: AuthoringConnection): ClientCatalog {
        val address = connection.realm()
        val request = CatalogFetchRequest(expectedGeneration = null)
        return when (val answer = connection.communicator.request(address.editorCatalogFetch, address, request).answered()) {
            is CatalogFetchResult.CatalogWrapper -> ClientCatalog(answer.value, bindings).also { catalog = it }
            else -> throw AuthoringUnavailable("The realm could not give its catalog.")
        }
    }

    private fun <T> CommunicationResult<T>.answered(): T =
        when (this) {
            is CommunicationResult.Success -> value
            is CommunicationResult.Failure -> throw AuthoringUnavailable("The realm did not answer.", error.cause)
        }

    private fun AuthoringConnection.realm() = RealmRouteScope(organizationId, realmId)

    private fun AuthoringConnection.service() = RealmServiceRouteScope(organizationId, realmId, serviceId)

    private class Snapshot(
        state: AuthoringState,
        catalog: ClientCatalog,
    ) {
        val observation: AuthoringObservationId = state.confirmedObservation
        val baseline = ScopedBaseline(catalog, state)
    }

    private companion object {
        /** How often one read follows the realm to another catalog before it gives up. */
        const val STATE_QUERIES = 3

        /** Waits for a hint, at most [time]. It holds no player's work: only the follower waits. */
        @Suppress("ForbiddenMethodCall/engineWaits")
        suspend fun pause(
            time: Duration,
            hints: Channel<Unit>,
        ) {
            withTimeoutOrNull(time) { hints.receive() }
        }
    }
}

private fun PrincipalId.toSkir() = SkirPrincipalId(kind = kind, id = id)
