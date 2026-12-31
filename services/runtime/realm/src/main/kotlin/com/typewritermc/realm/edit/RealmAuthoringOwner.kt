package com.typewritermc.realm.edit

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.boundPaths
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.authoring.edit.conflicts
import com.typewritermc.authoring.edit.expectations
import com.typewritermc.authoring.edit.factKey
import com.typewritermc.authoring.edit.requiredExpectations
import com.typewritermc.authoring.of
import com.typewritermc.authoring.text
import com.typewritermc.events.EventDefinition
import com.typewritermc.failures.findExceptional
import com.typewritermc.identity.PrincipalId
import com.typewritermc.loader.api.EngineCoverage
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewDelta
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.ServerKnowledge
import com.typewritermc.realm.authoring.counting
import com.typewritermc.realm.authoring.savedState
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.formula.CommitRepairs
import com.typewritermc.realm.formula.EditedContent
import com.typewritermc.realm.formula.commitRepairs
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.EventProjection
import com.typewritermc.services.libs.telemetry.LogSeverity
import com.typewritermc.services.libs.telemetry.MainSpanScope
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.mainSpan
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringActor
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.AuthoringInvalid
import skirout.editor.v1.authoring.AuthoringReceipt
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitFieldEditRequest
import skirout.editor.v1.authoring.CommitFieldEditResponse
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.authoring.UndoConflict
import skirout.editor.v1.authoring.UndoObstacle
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/**
 * Owns admission of prepared edits into the saved authoring state for one Realm.
 *
 * Admission serializes catalog checks, expected fact comparison, intent replay, mandatory guard validation,
 * storage persistence, and replacement view installation. Missing guards are rejected even when the supplied
 * expectations match. Storage failure invalidates the view for a coherent reload before further reads.
 * A committed edit updates saved authoring only; checking and publication have separate owners.
 *
 * Every commit is remembered with what it changed, for [kept] commits. An undo is a commit that takes those
 * changes back, admitted under the same lock. [committed] hears each commit once, after it is saved and installed; a resend
 * that answers with an earlier commit is none. It runs under that lock, so it must return at once.
 */
@Suppress("LongParameterList")
internal class RealmAuthoringOwner(
    private val storage: AuthoringStorage,
    private val views: AuthoringViewStore,
    private val findings: () -> List<FindingSet>,
    private val telemetry: ServiceTelemetry,
    private val committed: (AuthoringCommit) -> Unit = {},
    private val kept: Int = COMMITS_KEPT,
    private val repairs: CommitRepairs = views.commitRepairs(),
) : AuthoringRepository {
    private val admission = Mutex()

    /** The log as storage has it, or null when a failed write left that unknown. */
    @Volatile
    private var known: AuthoringLog? = storage.log()

    /** The log for a writer, which holds admission. Only a writer keeps what it read, so a reader cannot put an older one back. */
    private fun log(): AuthoringLog = known ?: storage.log().also { known = it }

    override val window: AdmissionWindow get() = (known ?: storage.log()).window

    suspend fun activateCatalog(
        next: AuthoringCatalogLease,
        install: () -> Unit,
        publish: () -> Unit,
    ) = admission.withLock {
        views.read { current ->
            if (current.catalog.generation != next.generation) {
                val replacement = views.prepare(AuthoringViewDelta(catalog = next))
                try {
                    install()
                } catch (failure: Throwable) {
                    replacement.catalog.close()
                    throw failure
                }
                views.install(replacement)
                publish()
            }
        }
    }

    /**
     * Installs a view that holds [coverage] when the current view holds another, under admission like [activateCatalog],
     * so a commit sees one coverage from its checks to its reply. It refuses no save: edits read no coverage.
     */
    suspend fun cover(coverage: EngineCoverage) =
        admission.withLock {
            if (views.read { it.coverage } != coverage) views.install(views.prepare(AuthoringViewDelta(coverage = coverage)))
        }

    /** Installs a view that knows [servers] when the current view knows something else, as [cover] does. */
    suspend fun know(servers: ServerKnowledge) =
        admission.withLock {
            if (views.read { it.servers } != servers) views.install(views.prepare(AuthoringViewDelta(servers = servers)))
        }

    override suspend fun commit(
        edit: PreparedEdit,
        attempt: EditAttempt,
    ): CommitPreparedEditResponse =
        when (val submitted = submit(attempt, edit.expectations) { current -> admit(current, edit) }) {
            is Submitted.Committed -> CommitPreparedEditResponse.CommittedWrapper(submitted.receipt)
            is Submitted.Refused -> submitted.response
            is Submitted.Reused -> CommitPreparedEditResponse.InvalidErrorWrapper(submitted.problem)
            Submitted.Forbidden -> CommitPreparedEditResponse.FORBIDDEN_ERROR
            Submitted.Unknown -> CommitPreparedEditResponse.UNKNOWN_SUBMISSION_ERROR
        }

    override suspend fun commitField(
        request: CommitFieldEditRequest,
        attempt: EditAttempt,
        standing: FieldEditStanding,
    ): CommitFieldEditResponse =
        when (val submitted = submit(attempt, request.ask.basis.expectations) { current -> admitField(current, request, standing) }) {
            is Submitted.Committed -> CommitFieldEditResponse.CommittedWrapper(submitted.receipt.commit)
            is Submitted.Refused -> submitted.response
            is Submitted.Reused -> CommitFieldEditResponse.InvalidErrorWrapper(submitted.problem)
            Submitted.Forbidden -> error("A filled field names nobody but its user.")
            Submitted.Unknown -> CommitFieldEditResponse.UNKNOWN_SUBMISSION_ERROR
        }

    override suspend fun undo(
        commit: AuthoringCommitId,
        attempt: EditAttempt,
    ): UndoAuthoringCommitResponse =
        when (val submitted = submit(attempt, emptyList()) { current -> admitUndo(current, commit, attempt.actor) }) {
            is Submitted.Committed -> UndoAuthoringCommitResponse.CommittedWrapper(submitted.receipt)
            is Submitted.Refused -> submitted.response
            is Submitted.Reused -> UndoAuthoringCommitResponse.InvalidErrorWrapper(submitted.problem)
            Submitted.Forbidden -> UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            Submitted.Unknown -> UndoAuthoringCommitResponse.UNKNOWN_SUBMISSION_ERROR
        }

    override suspend fun submission(
        caller: SkirPrincipalId,
        key: SubmissionKey,
        window: AdmissionWindow,
        request: String,
    ): QueryAuthoringSubmissionResponse =
        admission.withLock {
            // A key the caller used again for another request says nothing about this one.
            val receipt = storage.receipt(caller, key)?.takeIf { it.request == request }
            when {
                receipt != null -> QueryAuthoringSubmissionResponse.CommittedWrapper(receipt.commit)
                log().proves(window) -> QueryAuthoringSubmissionResponse.NOT_COMMITTED
                else -> QueryAuthoringSubmissionResponse.UNKNOWN_SUBMISSION_ERROR
            }
        }

    override suspend fun history(
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit> = storage.commits(after = 0, before = before, limit = limit)

    /**
     * Runs [admit] for an attempt that never committed, and saves what it accepts. Kept evidence comes first: an attempt
     * that committed answers with its commit and applies nothing. The lookup runs under admission, so of concurrent
     * resends one applies. Without a receipt, only an open window proves that the attempt never committed. Past that,
     * the saved values cannot tell either, since they may have changed and changed back. [expectations] is what the attempt
     * was made from.
     */
    private suspend fun <Response : Any> submit(
        attempt: EditAttempt,
        expectations: List<EditExpectation>,
        admit: (AuthoringView) -> Admission<Response>,
    ): Submitted<Response> =
        admission.withLock {
            if (!attempt.actor.maySpeakForOthers && attempt.actor.namesOthers) return@withLock Submitted.Forbidden
            val receipt = storage.receipt(attempt.actor.principal, attempt.key)
            when {
                receipt == null -> {
                    if (!log().proves(attempt.window)) return@withLock Submitted.Unknown
                }

                receipt.request == attempt.request -> {
                    return@withLock views.capture().use { Submitted.Committed(reply(receipt.commit.id, it.root, attempt.reply)) }
                }

                else -> {
                    return@withLock Submitted.Reused(
                        invalidRequest("submission_reused", "Submission ${attempt.key} was committed with a different request."),
                    )
                }
            }
            // Admission holds only the admission lock, which every writer takes, so the saved view cannot move while
            // names are bound and readers are not blocked. Findings are read once the view lock is released, since the
            // check runtime takes the view lock under its own.
            views.capture().use { lease ->
                when (val admitted = judged(attempt, expectations) { admit(lease.root) }) {
                    is Admission.Refused -> {
                        Submitted.Refused(admitted.response)
                    }

                    is Admission.Accepted -> {
                        val (commit, saved) = install(lease.root, admitted, attempt)
                        saved.use { Submitted.Committed(reply(commit, it.root, attempt.reply)) }
                    }
                }
            }
        }

    /**
     * What [admit] decides about [attempt], with a log line when that takes long: the first read of a view runs the hooks of
     * everything the save changed, and one of an extension may hang. Closes the view it accepted when this is cancelled.
     */
    private suspend fun <Response : Any> judged(
        attempt: EditAttempt,
        expectations: List<EditExpectation>,
        admit: () -> Admission<Response>,
    ): Admission<Response> {
        var admitted: Admission<Response>? = null
        try {
            return telemetry.mainSpan("realm.commit.judge", JUDGING_FAILED) { scope ->
                val about = { expectations.map { it.location().resource.value }.distinct().joinToString() }
                logWhenSlow(scope, 1.seconds, { "Judging commit ${attempt.key.value}, editing ${about()}" }) {
                    admit().also { admitted = it }
                }
            }
        } catch (failure: Throwable) {
            (admitted as? Admission.Accepted)?.view?.catalog?.close()
            throw failure
        }
    }

    /** The receipt of [commit] with the part of [saved] the caller asked for, recording the graph work of judging it. */
    private fun reply(
        commit: AuthoringCommitId,
        saved: AuthoringView,
        scope: AuthoringScope,
    ): AuthoringReceipt =
        AuthoringReceipt(
            commit = commit,
            state = views.counting(GraphOperation.COMMIT_REPLY) { work -> saved.savedState(findings, scope, window, work) },
        )

    /**
     * Makes the edit [request] asks for and checks it as any other. What the user looked at is compared first: a field that
     * is gone or became another type is a conflict with that, and only a refusal when they never saw it.
     */
    private fun admitField(
        current: AuthoringView,
        request: CommitFieldEditRequest,
        standing: FieldEditStanding,
    ): Admission<CommitFieldEditResponse> {
        when (standing) {
            FieldEditStanding.Allowed -> {}

            is FieldEditStanding.Forbidden -> {
                return Admission.Refused(CommitFieldEditResponse.ForbiddenErrorWrapper(standing.problem))
            }

            FieldEditStanding.Unverified -> {
                return Admission.Refused(CommitFieldEditResponse.UNVERIFIED_ERROR)
            }
        }
        val basis = request.ask.basis
        stale(current, basis.catalog, basis.expectations)?.let { return Admission.Refused(it.forField()) }
        if (!current.catalog.checked.isEvent(request.ask.event)) {
            return Admission.Refused(
                CommitFieldEditResponse.InvalidErrorWrapper(invalidRequest("invalid_event", "The realm knows no such event.")),
            )
        }
        val into =
            request.ask.event
                .boundPaths()
                .single()
        val stored =
            current.filled(into.location, into.expected, request.value)
                ?: return Admission.Refused(
                    CommitFieldEditResponse.RejectedErrorWrapper(
                        listOf(ValueProblem(location = into.location, code = "field_type_changed")),
                    ),
                )
        val edit =
            PreparedEdit(
                catalog = basis.catalog,
                expectations = basis.expectations,
                intents = listOf(EditIntent.createSetValue(at = into.location, value = stored)),
            )
        return when (val admitted = admit(current, edit)) {
            is Admission.Refused -> Admission.Refused(admitted.response.forField())
            is Admission.Accepted -> admitted
        }
    }

    /** Why an edit made from [catalog] and [expectations] is outdated on [current], or null when all of it still holds. */
    private fun stale(
        current: AuthoringView,
        catalog: CatalogGeneration,
        expectations: List<EditExpectation>,
    ): CommitPreparedEditResponse? {
        if (catalog != current.catalog.generation) {
            return CommitPreparedEditResponse.CatalogChangedErrorWrapper(current.catalog.generation)
        }
        val conflicts = current.facts.conflicts(expectations)
        return if (conflicts.isEmpty()) null else CommitPreparedEditResponse.ConflictErrorWrapper(conflicts)
    }

    /** Checks [edit] on [current]. The first plan decides whether it is accepted, whatever binding names does later. */
    private fun admit(
        current: AuthoringView,
        edit: PreparedEdit,
    ): Admission<CommitPreparedEditResponse> {
        stale(current, edit.catalog, edit.expectations)?.let { return Admission.Refused(it) }
        val values = current.facts
        val proposed =
            when (val proposal = current.propose(edit, GraphOperation.COMMIT_JUDGE)) {
                is Proposal.Refused -> return Admission.Refused(CommitPreparedEditResponse.RejectedErrorWrapper(proposal.problems))
                is Proposal.Accepted -> proposal
            }
        val plan = proposed.plan
        val candidate = proposed.view
        val required =
            values.requiredExpectations(
                edit,
                plan,
            )
        val given = edit.expectations.mapTo(hashSetOf()) { it.factKey() }
        val missing = required.filter { it.factKey() !in given }
        if (missing.isNotEmpty()) {
            candidate.catalog.close()
            return Admission.Refused(
                CommitPreparedEditResponse.RejectedErrorWrapper(
                    missing.map { ValueProblem(location = it.location(), code = "missing_expectation") },
                ),
            )
        }
        val edited = EditedContent(plan.resources.keys, proposed.stated, plan.relations.created, plan.relations.removals)
        return Admission.Accepted(plan, candidate, undoes = null, edited = edited) { repairs ->
            current.propose(edit, GraphOperation.COMMIT_JUDGE, repairs)
        }
    }

    /**
     * Checks that taking [commit] back leaves everything else as it is saved in [current]: nobody wrote what it wrote
     * since, not even back to the same value, the saved values are the ones it left, and nothing elsewhere would break.
     */
    private fun admitUndo(
        current: AuthoringView,
        commit: AuthoringCommitId,
        actor: AuthoringActor,
    ): Admission<UndoAuthoringCommitResponse> {
        val remembered = storage.commits(after = 0, before = null, limit = kept)
        val undone =
            remembered.firstOrNull { it.id == commit }
                ?: return Admission.Refused(UndoAuthoringCommitResponse.HISTORY_UNAVAILABLE_ERROR)
        // The verified principal grants the undo. Who a service says it acts for is its own claim, so it only narrows
        // what the service may undo: one player's commit is not undone in the name of another.
        if (undone.actor.principal != actor.principal || undone.actor.initiatedBy != actor.initiatedBy) {
            return Admission.Refused(UndoAuthoringCommitResponse.FORBIDDEN_ERROR)
        }

        fun refused(conflicts: List<UndoConflict>) = Admission.Refused(UndoAuthoringCommitResponse.UndoConflictErrorWrapper(conflicts))
        val later = remembered.takeWhile { it.position > undone.position }
        undone.undoneBy(later)?.let { return Admission.Refused(UndoAuthoringCommitResponse.AlreadyUndoneErrorWrapper(it)) }
        val obstacles = undone.obstacles(later)
        if (obstacles.isNotEmpty()) return refused(obstacles)
        val reversed =
            when (val reversal = reverse(undone.changes, current.resources)) {
                is Reversal.Differs -> return refused(reversal.at.map { UndoConflict(at = it, obstacle = UndoObstacle.DIFFERS) })
                is Reversal.Reversed -> reversal
            }
        return when (val proposed = current.propose(reversed, GraphOperation.COMMIT_JUDGE)) {
            is Proposal.Refused -> {
                if (proposed.reliedOn.isEmpty()) {
                    Admission.Refused(UndoAuthoringCommitResponse.RejectedErrorWrapper(proposed.problems))
                } else {
                    refused(proposed.reliedOn.map { UndoConflict(at = it, obstacle = UndoObstacle.RELIED_ON) })
                }
            }

            is Proposal.Accepted -> {
                Admission.Accepted(proposed.plan, proposed.view, undoes = commit, edited = EditedContent(emptySet())) { repairs ->
                    current.propose(reversed, GraphOperation.COMMIT_JUDGE, repairs)
                }
            }
        }
    }

    /**
     * Binds the names [accepted] makes resolve, then saves the result with its receipt and history and installs it under
     * the view lock, retaining the installed view.
     */
    private suspend fun install(
        current: AuthoringView,
        accepted: Admission.Accepted,
        attempt: EditAttempt,
    ): Pair<AuthoringCommitId, AuthoringLease> {
        val (final, next) = withRepairs(current, accepted, attempt.key)
        val log = log().next(kept)
        val commit =
            AuthoringCommit(
                id = AuthoringCommitId(value = UUID.randomUUID().toString()),
                position = log.position,
                actor = attempt.actor,
                // Skir carries milliseconds, so a finer instant would read back differently than it was made.
                committedAt = Instant.now().truncatedTo(ChronoUnit.MILLIS),
                changes =
                    (final.resources.keys + final.removedResources).flatMap { id ->
                        savedChanges(id, current.resources[id], final.resources[id])
                    },
                undoes = accepted.undoes,
            )
        try {
            views.read { latest ->
                check(latest === current) { "The view moved under the admission lock." }
                storage.persistAtomic(final, commit, attempt, log)
                known = log
                views.install(next)
            }
        } catch (failure: Throwable) {
            // The write may have landed before its result was lost, so the log is read again like the view.
            known = null
            views.invalidate(storage::readCoherent)
            runCatching { next.catalog.close() }.exceptionOrNull()?.let(failure::addSuppressed)
            throw failure
        }
        return views.retain(next.readContext).also { committed(commit) }.let { commit.id to it }
    }

    /**
     * The plan and view the commit installs: the accepted plan with the realm owned writes that follow it, or that plan alone when
     * there are none, they are rejected, or binding fails, so a broken extension never refuses a creator's edit. Hook
     * failures are already values inside the graph. Only cancellation and fatal errors fail the commit, and every path
     * closes the view it does not return.
     */
    private suspend fun withRepairs(
        current: AuthoringView,
        accepted: Admission.Accepted,
        submission: SubmissionKey,
    ): Pair<AuthoringMutationPlan, AuthoringView> {
        // A cancellation can also end this before the span starts or after it, so the view is closed around it.
        var held = accepted.view
        try {
            return repaired(current, accepted, submission) { held = it }
        } catch (failure: Throwable) {
            held.catalog.close()
            throw failure
        }
    }

    private suspend fun repaired(
        current: AuthoringView,
        accepted: Admission.Accepted,
        submission: SubmissionKey,
        replacing: (AuthoringView) -> Unit,
    ): Pair<AuthoringMutationPlan, AuthoringView> =
        telemetry.mainSpan("realm.commit.bind", BINDING_FAILED) { scope ->
            val plan = accepted.plan
            val candidate = accepted.view
            val changed = plan.resources.keys + plan.removedResources
            try {
                val intents =
                    views.counting(GraphOperation.COMMIT_BIND) { work ->
                        logWhenSlow(
                            scope,
                            1.seconds,
                            { "Binding names for commit ${submission.value}, editing ${changed.joinToString { it.value }}" },
                        ) {
                            repairs.intents(current, candidate, accepted.edited, work)
                        }
                    }
                when (val repaired = if (intents.isEmpty()) null else accepted.with(intents)) {
                    null -> {
                        plan to candidate
                    }

                    is Proposal.Accepted -> {
                        replacing(repaired.view)
                        candidate.catalog.close()
                        repaired.plan to repaired.view
                    }

                    is Proposal.Refused -> {
                        val problems =
                            repaired.problems.joinToString {
                                "${it.location.resource.value} ${it.location.path.text}: ${it.code}"
                            }
                        scope.event(
                            "realm.commit.bind.rejected",
                            EventProjection.log(LogSeverity.WARN, "Repairs rejected for commit ${submission.value}: $problems"),
                        )
                        plan to candidate
                    }
                }
            } catch (failure: Throwable) {
                if (failure.findExceptional() != null) throw failure
                scope.event(
                    "realm.commit.bind.skipped",
                    EventProjection.log(LogSeverity.WARN, "Repairs skipped for commit ${submission.value}."),
                ) {
                    exception(failure)
                }
                plan to candidate
            }
        }

    /** What admission decided about an attempt that never committed. */
    private sealed interface Admission<out Response : Any> {
        class Refused<Response : Any>(
            val response: Response,
        ) : Admission<Response>

        /**
         * The accepted [plan] and the [view] it makes, whose catalog the owner closes; [with] plans it with repairs. The
         * formulas of [edited] bind their names; an undo edits none, since what it puts back is bound already.
         */
        class Accepted(
            val plan: AuthoringMutationPlan,
            val view: AuthoringView,
            val undoes: AuthoringCommitId?,
            val edited: EditedContent,
            val with: (List<EditIntent>) -> Proposal,
        ) : Admission<Nothing>
    }

    /** What became of one attempt. */
    private sealed interface Submitted<out Response : Any> {
        class Committed(
            val receipt: AuthoringReceipt,
        ) : Submitted<Nothing>

        class Refused<Response : Any>(
            val response: Response,
        ) : Submitted<Response>

        class Reused(
            val problem: AuthoringInvalid,
        ) : Submitted<Nothing>

        data object Forbidden : Submitted<Nothing>

        data object Unknown : Submitted<Nothing>
    }
}

/** What refused the edit of a filled field, as the field's caller hears it. Success and unknown attempts are told apart before. */
private fun CommitPreparedEditResponse.forField(): CommitFieldEditResponse =
    when (this) {
        is CommitPreparedEditResponse.ConflictErrorWrapper -> CommitFieldEditResponse.ConflictErrorWrapper(value)
        is CommitPreparedEditResponse.RejectedErrorWrapper -> CommitFieldEditResponse.RejectedErrorWrapper(value)
        is CommitPreparedEditResponse.CatalogChangedErrorWrapper -> CommitFieldEditResponse.CatalogChangedErrorWrapper(value)
        else -> unknownVariant(this)
    }

/** Whether [value] is a whole event of a type this catalog declares, whatever its sender said about it. */
private fun CheckedCatalog.isEvent(value: DataValue): Boolean {
    val type = (value as? DataValue.NamedWrapper)?.value?.actualType?.use ?: return false
    if (!isReadableAs(type, EventDefinition.id.use())) return false
    return (resolve(type) as? Resolution.Ready)?.value?.complete(value) is CompletenessResult.Complete
}

/** The transport proves who a user is, so only a service, which acts for people, may name others in an edit. */
private val AuthoringActor.maySpeakForOthers: Boolean get() = principal.kind == PrincipalId.SERVICE

private val AuthoringActor.namesOthers: Boolean get() = initiatedBy != null || participants.isNotEmpty()

private val JUDGING_FAILED = ErrorSlug.of("realm-commit-judging-failed")

private val BINDING_FAILED = ErrorSlug.of("realm-commit-binding-failed")

/**
 * Logs [message] on [scope] once [after] has passed while [block] still runs, also when the caller is cancelled
 * meanwhile. Nothing is logged after this returns, so the caller may close [scope] right away. It runs on
 * [Dispatchers.Default], so a [block] that blocks a single threaded dispatcher still gets its line. The one helper for a
 * call that may hang under a lock.
 */
internal fun <T> logWhenSlow(
    scope: MainSpanScope,
    after: Duration,
    message: () -> String,
    block: () -> T,
): T {
    val lock = Any()
    var running = true
    val warning =
        CoroutineScope(Dispatchers.Default).launch {
            delay(after)
            val projection = EventProjection.log(LogSeverity.WARN, "Still running after $after: ${message()}")
            synchronized(lock) { if (running) scope.event("realm.slow", projection) }
        }
    try {
        return block()
    } finally {
        synchronized(lock) { running = false }
        warning.cancel()
    }
}

/**
 * Locates a required expectation for a missing-guard problem. Required expectations are always
 * resource scoped; the realm-wide resource id set is only observed by reads and never required.
 */
internal fun EditExpectation.location(): ValueLocation =
    when (this) {
        is EditExpectation.ValueWrapper -> value.at
        is EditExpectation.ConfigurationWrapper -> value.at
        is EditExpectation.ResourceWrapper -> ValueLocation.of(value.id)
        is EditExpectation.ExistsWrapper -> value.at
        is EditExpectation.LinksWrapper -> ValueLocation.of(value.resource)
        is EditExpectation.TypesWrapper -> ValueLocation.of(value.resource)
        is EditExpectation.ResourceIdsWrapper -> error("Resource id set expectations are never required for commit admission.")
        else -> unknownVariant(this)
    }
