package com.typewritermc.realm.publication

import build.skir.Serializers
import com.surrealdb.RecordId
import com.surrealdb.Surreal
import com.typewritermc.engine.CompilationResult
import com.typewritermc.engine.CompiledArtifact
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.storage.CalendarSubscription
import com.typewritermc.realm.storage.DeadlineSubscription
import com.typewritermc.realm.storage.decodeSkir
import com.typewritermc.realm.storage.encodeSkir
import com.typewritermc.realm.storage.forgetDeadlines
import com.typewritermc.realm.storage.inTransaction
import com.typewritermc.realm.storage.running
import com.typewritermc.realm.storage.selectStoredPublication
import com.typewritermc.realm.storage.waiting
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.mainSpanScope
import com.typewritermc.types.toResourceId
import com.typewritermc.types.unknownVariant
import io.opentelemetry.context.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.compilation_root.CompilationRoot
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.publication.DiagnosticEvidence
import skirout.editor.v1.publication.EngineImplementationInputs
import skirout.editor.v1.publication.PublicationActivationPhase
import skirout.editor.v1.publication.PublicationAttempt
import skirout.editor.v1.publication.PublicationBaseline
import skirout.editor.v1.publication.PublicationBlockers
import skirout.editor.v1.publication.PublicationCandidateId
import skirout.editor.v1.publication.PublicationFailure
import skirout.editor.v1.publication.PublicationPendingReview
import skirout.editor.v1.publication.PublicationState
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.publication.PublicationViewId
import skirout.editor.v1.publication.PublishedRoot
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.PublicationId
import java.time.Clock
import java.util.UUID
import java.util.logging.Logger

sealed interface PublicationResult {
    data object Publishing : PublicationResult

    data class Activated(
        val publication: PublicationId,
        val content: PublishedContent,
    ) : PublicationResult

    data class Blocked(
        val blockers: PublicationBlockers,
    ) : PublicationResult

    data object NoChanges : PublicationResult

    data class CandidateChanged(
        val view: PublicationViewId,
    ) : PublicationResult
}

interface PublicationAttemptStore {
    suspend fun start(
        id: PublicationId,
        catalog: CatalogGeneration,
        engineInputs: EngineImplementationInputs,
    )

    suspend fun phase(
        id: PublicationId,
        phase: PublicationState,
    )

    suspend fun blocked(
        id: PublicationId,
        findings: List<Diagnostic>,
    )

    /**
     * Selects [result], storing the record each of its [roots] was compiled from. Only the [deadlines] subscriptions wait
     * for stored values or follow a schedule from then on. It fails while any other one still waits for a value. What
     * another one runs for its schedule goes with it, and whoever is still working on that can no longer complete it.
     */
    suspend fun install(
        result: PublishedContent,
        roots: List<PublishedRoot>,
        deadlines: Set<String> = emptySet(),
    )

    /** The roots [publication] released, each with the record it was compiled from. */
    suspend fun publishedRoots(publication: PublicationId): List<PublishedRoot>

    suspend fun interruptUnfinished()
}

/**
 * Owns saved content assessment, the reviewed candidate, and selection of a new immutable publication.
 *
 * Refresh evaluates a retained saved view without storing blobs or changing selection. Publish freezes only
 * the current Ready candidate after rechecking saved root, baseline, invalidation revision, and engine inputs.
 * Blob storage precedes transactional selection of the descriptor. Engines consume that selection independently.
 *
 * One release runs at a time, while later saved edits can produce the next review beside the frozen release.
 * Candidate leases keep their catalog callbacks alive through assessment and release. Closing stops observation
 * and waits for the active release before dropping retained preparation state.
 *
 * The coordinator orders acceptance, compilation, artifact storage and selection, so it holds each of those parts.
 */
@Suppress("LongParameterList")
internal class RealmPublicationCoordinator(
    private val acceptance: PublicationAcceptance,
    private val attempts: PublicationAttemptStore,
    private val artifacts: RegisteredCompiledArtifactStore,
    private val engine: EngineImplementationSource,
    private val compilation: CompiledArtifactProducerRegistry,
    private val results: PublicationResults,
    private val deadlines: DeadlineReview,
    private val findings: () -> List<FindingSet>,
) {
    private val gate = Mutex()
    private val evaluation = Mutex()

    // Guards this coordinator's review state. Lock order: this lock first, then the authoring store's (any read of
    // [acceptance]), never the other way round. A refresh judges findings on saved content while it holds this lock, so a
    // path that held the store's lock and then waited for this one would deadlock against it.
    private val lock = Any()
    private val wakeups = Channel<Unit>(Channel.CONFLATED)
    private var observer: Job? = null
    private var prepared: Prepared? = null
    private var releasing: Release? = null
    private var closed = false
    private var invalidationRevision = 0L
    private val mutableView =
        MutableStateFlow(
            PublicationView(
                id = nextViewId(),
                status = PublicationStatus.createChecking(baseline = PublicationBaseline.INITIAL, findings = emptyList()),
            ),
        )
    val views: StateFlow<PublicationView> = mutableView

    // The checking view served in place of a settled one judged on an earlier saved state, kept while that settled
    // view stays the latest, so its readers follow one identity.
    private var stale: Pair<PublicationViewId, PublicationView>? = null

    /**
     * The review as a reader may see it now. A settled view (empty, current, ready or blocked) is served only while it
     * was judged on the current saved state, with the invalidation count and engine inputs it was judged with, the same
     * check a publish applies; until a refresh judges a newer save, the review reads as checking.
     */
    fun served(): PublicationView =
        synchronized(lock) {
            acceptance.withCurrent { current ->
                val view = mutableView.value
                val prepared = prepared
                if (!view.status.settled || prepared?.judgedOn(current) == true) return@withCurrent view
                stale?.takeIf { it.first == view.id }?.second
                    ?: PublicationView(
                        id = nextViewId(),
                        status =
                            PublicationStatus.createChecking(
                                baseline = prepared?.baseline ?: PublicationBaseline.INITIAL,
                                findings = emptyList(),
                            ),
                    ).also { stale = view.id to it }
            }
        }

    /** Whether this preparation was judged on [current] with this coordinator's invalidation count and engine inputs. */
    private fun Prepared.judgedOn(current: AuthoringView): Boolean =
        revision == invalidationRevision && lease.root === current && this@RealmPublicationCoordinator.engine.compatible(engine)

    @Volatile private var latest: PublicationAttempt? = null

    fun currentAttempt(): PublicationAttempt? = latest

    private suspend fun restoreIfStillSelected(
        expected: PublishedContent,
        compiled: List<CompiledArtifact>,
    ): Boolean =
        gate.withLock {
            if (synchronized(lock) { closed }) return@withLock false
            if (results.selected() != expected) return@withLock false
            artifacts.restoreSelected(expected, compiled)
            true
        }

    suspend fun recoverInterrupted() =
        gate.withLock {
            attempts.interruptUnfinished()
            artifacts.reconcile(results.selected())
        }

    fun start(
        scope: CoroutineScope,
        changes: Flow<Long>,
    ) {
        check(observer == null)
        observer =
            scope.launch {
                launch { deadlines.changes.collect { invalidate() } }
                merge(changes.map { Unit }, wakeups.receiveAsFlow())
                    .collectLatest { refresh() }
            }
    }

    /** Coalesces publication completion with saved input invalidations. */
    fun invalidate() {
        synchronized(lock) { invalidationRevision++ }
        wakeups.trySend(Unit)
    }

    /**
     * Interrupts a release that waits for an event to finish its moment, and has no later one wait. A realm that stops
     * calls it before it stops what finishes that moment, which then goes on when the realm starts again.
     */
    fun stopWaiting() = deadlines.stopWaiting()

    suspend fun close() {
        synchronized(lock) { closed = true }
        observer?.cancelAndJoin()
        observer = null
        wakeups.close()
        gate.withLock {
            synchronized(lock) {
                prepared?.lease?.close()
                prepared = null
            }
        }
    }

    suspend fun refresh() =
        evaluation.withLock {
            val revision = synchronized(lock) { invalidationRevision }
            var capture: AuthoringLease? = null
            var retained = false
            var baseline: PublicationBaseline = PublicationBaseline.INITIAL
            try {
                val captured = acceptance.capture()
                capture = captured
                val selected = results.selected()
                baseline = selected.baseline()
                val inputs = engine.capture()
                val alreadyPrepared =
                    synchronized(lock) {
                        val current = prepared
                        current != null && current.lease.root === captured.root && current.baseline == baseline &&
                            current.engine == inputs &&
                            current.revision == revision
                    }
                if (alreadyPrepared) return@withLock
                synchronized(lock) {
                    if (closed) return@withLock
                    if (releasing ==
                        null
                    ) {
                        update(PublicationStatus.createChecking(baseline = baseline, findings = capturedFindings(captured.root)))
                    }
                }
                val assessment = acceptance.evaluate(captured)
                val compilationInputs = CompilationInputs(captured.root, assessment.resources)
                val compiled = with(compilationInputs) { compilation.compile() }
                val successful = compiled.filterIsInstance<CompilationResult.Success>().map { it.artifact }
                val failed = compiled.filterIsInstance<CompilationResult.Blocked>()
                val candidateRoots = compiled.mapTo(linkedSetOf()) { it.root }
                val published = selected?.let { attempts.publishedRoots(it.publication) }.orEmpty().records()
                val evidence = assessment.evidence
                val waiting = deadlines.review(selected, captured.root, assessment.resources, successful)
                val found = assessment.findings + failed.flatMap { it.diagnostics } + waiting.findings
                val blockers =
                    found
                        .filter { it.severity == DiagnosticSeverity.ERROR }
                        .distinctBy { it.id }
                        .map { finding -> finding.blocker(evidence[finding.id]) }
                val notices =
                    found
                        .distinctBy { it.id }
                        .mapNotNull { finding -> finding.notice(evidence[finding.id]) }
                val status =
                    if (blockers.isNotEmpty()) {
                        PublicationStatus.createBlocked(
                            baseline = baseline,
                            blockers = blockers.blockers(),
                            notices = notices,
                            confirmedChanges =
                                PublicationComparison.confirmedChanges(
                                    selected,
                                    successful,
                                    candidateRoots,
                                    inputs,
                                    published,
                                ),
                            pendingRoots = failed.map { it.root },
                        )
                    } else {
                        when (val comparison = PublicationComparison.between(selected, successful, inputs, published)) {
                            PublicationComparison.Unchanged -> {
                                if (selected != null && !restoreIfStillSelected(selected, successful)) {
                                    invalidate()
                                    return@withLock
                                }
                                selected?.let { PublicationStatus.createCurrent(selected = it.publication, notices = notices) }
                                    ?: PublicationStatus.createEmpty(notices = notices)
                            }

                            is PublicationComparison.Changed -> {
                                PublicationStatus.createReady(
                                    candidate = PublicationCandidateId(value = UUID.randomUUID().toString()),
                                    baseline = baseline,
                                    changes = comparison.delta,
                                    notices = notices,
                                )
                            }
                        }
                    }
                val next = Prepared(captured, inputs, baseline, successful, status, revision, waiting.kept)
                synchronized(lock) {
                    acceptance.withCurrent { current ->
                        if (!closed && current === captured.root && engine.compatible(inputs) && invalidationRevision == revision) {
                            val old = prepared
                            prepared = next
                            retained = true
                            if (old !== releasing?.candidate) old?.lease?.close()
                            updateForPrepared(next)
                        }
                    }
                }
            } catch (failure: Exception) {
                failure.rethrowExceptional()
                synchronized(lock) {
                    if (!closed && releasing == null) {
                        update(
                            PublicationStatus.createUnavailable(
                                baseline = baseline,
                                failure =
                                    PublicationFailure.EvaluationInterruptedWrapper(
                                        failure.message ?: "Saved content could not be checked",
                                    ),
                                findings = capture?.let { capturedFindings(it.root) }.orEmpty(),
                            ),
                        )
                    }
                }
            } finally {
                if (!retained) capture?.close()
            }
        }

    suspend fun publish(
        candidate: PublicationCandidateId,
        onTransition: suspend (PublicationAttempt) -> Unit = {},
    ): PublicationResult {
        if (!gate.tryLock()) return PublicationResult.Publishing
        var release: Release? = null
        var installed = false
        try {
            val selected = results.selected()
            val frozen =
                synchronized(lock) {
                    acceptance.withCurrent { current ->
                        val prepared = prepared
                        val status = prepared?.status
                        if (!closed && mutableView.value.status is PublicationStatus.ReadyWrapper &&
                            prepared != null && status is PublicationStatus.ReadyWrapper && status.value.candidate == candidate &&
                            prepared.judgedOn(current) && prepared.baseline == selected.baseline()
                        ) {
                            Release(
                                prepared,
                                PublicationId(value = UUID.randomUUID().toString()),
                                PublicationActivationPhase.STORING,
                            ).also {
                                releasing = it
                                updateForPrepared(prepared)
                            }
                        } else {
                            null
                        }
                    }
                } ?: return served().let { view ->
                    when (view.status) {
                        is PublicationStatus.EmptyWrapper, is PublicationStatus.CurrentWrapper -> PublicationResult.NoChanges
                        else -> PublicationResult.CandidateChanged(view.id)
                    }
                }
            release = frozen
            val inputs = frozen.candidate.engine
            val catalog = frozen.candidate.lease.root.catalog.generation
            val id = frozen.id
            attempts.start(id, catalog, inputs)

            suspend fun announce(state: PublicationState) {
                val attempt = PublicationAttempt(id = id, catalog = catalog, engineInputs = inputs, state = state)
                latest = attempt
                notifyTransition(attempt, onTransition)
            }
            announce(PublicationState.COMPILING)
            val content = artifacts.store(id, catalog, inputs.token.value, frozen.candidate.artifacts)
            attempts.phase(id, PublicationState.ACTIVATING)
            installed =
                deadlines.holding(frozen.candidate.deadlines) {
                    synchronized(lock) {
                        releasing = frozen.copy(phase = PublicationActivationPhase.ACTIVATING)
                        prepared?.let(::updateForPrepared)
                    }
                    announce(PublicationState.ACTIVATING)
                    deadlines.awaitMoments(frozen.candidate.deadlines)
                    engine.activate(inputs) {
                        attempts.install(content, frozen.candidate.publishedRoots(), frozen.candidate.deadlines)
                        true
                    }
                }
            if (!installed) {
                val findings =
                    listOf(publicationDiagnostic("engine_inputs_changed", "Engine requirements changed. Review saved content again."))
                attempts.blocked(id, findings)
                announce(PublicationState.BlockedWrapper(findings))
                return PublicationResult.Blocked(findings.map { it.blocker(evidence = null) }.blockers())
            }
            artifacts.selected(content)
            announce(PublicationState.COMPLETE)
            return PublicationResult.Activated(id, content)
        } catch (failure: Throwable) {
            release?.let { current ->
                if (!installed) withContext(NonCancellable) { attempts.phase(current.id, PublicationState.INTERRUPTED) }
                synchronized(lock) {
                    update(
                        PublicationStatus.createUnavailable(
                            baseline = current.candidate.baseline,
                            failure = PublicationFailure.PublicationInterruptedWrapper(current.id),
                            findings = emptyList(),
                        ),
                    )
                }
            }
            throw failure
        } finally {
            synchronized(lock) {
                releasing = null
                release?.candidate?.let { frozen ->
                    if (prepared === frozen) prepared = null
                    frozen.lease.close()
                }
                if (release != null &&
                    installed
                ) {
                    update(
                        PublicationStatus.createChecking(
                            baseline = PublicationBaseline.SelectedWrapper(release.id),
                            findings = emptyList(),
                        ),
                    )
                }
            }
            gate.unlock()
            invalidate()
        }
    }

    private fun capturedFindings(root: AuthoringView) = acceptance.judged(findings(), root)

    private fun updateForPrepared(next: Prepared) {
        val active = releasing
        if (active == null) {
            update(next.status)
            return
        }
        val status = active.candidate.status as PublicationStatus.ReadyWrapper
        val pending = (next.status as? PublicationStatus.BlockedWrapper)?.value
        val pendingRoots = pending?.pendingRoots.orEmpty()
        val later =
            if (next === active.candidate) {
                PublicationPendingReview.partial()
            } else {
                PublicationPendingReview(
                    findings = capturedFindings(next.lease.root),
                    confirmedChanges =
                        PublicationComparison.confirmedChanges(
                            PublicationRuntimeContent.prepared(active.candidate.artifacts, active.candidate.engine),
                            next.artifacts,
                            next.artifacts.mapTo(linkedSetOf()) { it.root } + pendingRoots,
                            next.engine,
                            active.candidate
                                .publishedRoots()
                                .records(),
                        ),
                    pendingRoots = pendingRoots,
                    blockers = pending?.blockers?.all.orEmpty(),
                    notices = next.status.notices,
                )
            }
        update(
            PublicationStatus.createPublishing(
                publication = active.id,
                phase = active.phase,
                releasing = status.value.changes,
                next = later,
            ),
        )
    }

    private fun update(status: PublicationStatus) {
        mutableView.value = PublicationView(id = nextViewId(), status = status)
    }

    private suspend fun notifyTransition(
        attempt: PublicationAttempt,
        callback: suspend (PublicationAttempt) -> Unit,
    ) {
        try {
            callback(attempt)
        } catch (failure: Exception) {
            failure.rethrowExceptional()
            Context.current().mainSpanScope()?.recordDegraded(TRANSITION_NOTIFICATION_FAILURE, failure)
        }
    }

    private data class Prepared(
        val lease: AuthoringLease,
        val engine: EngineImplementationInputs,
        val baseline: PublicationBaseline,
        val artifacts: List<CompiledArtifact>,
        val status: PublicationStatus,
        val revision: Long,
        val deadlines: Set<String>,
    ) {
        /** Each compiled root with the saved record it was compiled from. */
        fun publishedRoots() = artifacts.map { PublishedRoot(root = it.root, record = lease.root.resources.getValue(it.root.resource)) }
    }

    private data class Release(
        val candidate: Prepared,
        val id: PublicationId,
        val phase: PublicationActivationPhase,
    )
}

private fun PublishedContent?.baseline(): PublicationBaseline =
    this?.let { PublicationBaseline.SelectedWrapper(it.publication) } ?: PublicationBaseline.INITIAL

/** Names each root's record; a root without one is a broken publication record, not an unnamed removal. */
private fun List<PublishedRoot>.records(): (CompilationRoot) -> AuthoringRecord {
    val records = associate { it.root to it.record }
    return { root -> checkNotNull(records[root]) { "The selected publication holds no record for ${root.resource.value}" } }
}

private val log: Logger = Logger.getLogger(RealmPublicationCoordinator::class.java.name)

private fun nextViewId() = PublicationViewId(value = UUID.randomUUID().toString())

/** Whether the review reached a verdict on its saved state, rather than checking it or failing to. */
private val PublicationStatus.settled: Boolean
    get() =
        this is PublicationStatus.EmptyWrapper || this is PublicationStatus.CurrentWrapper ||
            this is PublicationStatus.ReadyWrapper || this is PublicationStatus.BlockedWrapper

internal class SurrealPublicationAttemptStore(
    private val database: Surreal,
    private val clock: Clock = Clock.systemUTC(),
) : PublicationAttemptStore {
    override suspend fun start(
        id: PublicationId,
        catalog: CatalogGeneration,
        engineInputs: EngineImplementationInputs,
    ) {
        database
            .query(
                "CREATE ONLY \$attempt CONTENT { catalog: \$catalog, engine_inputs: \$inputs, state: 'checking', selected: false, findings: [] };",
                mapOf(
                    "attempt" to RecordId("publication_attempt", id.value),
                    "catalog" to catalog.value,
                    "inputs" to encodeSkir(EngineImplementationInputs.serializer, engineInputs),
                ),
            ).take(0)
    }

    override suspend fun phase(
        id: PublicationId,
        phase: PublicationState,
    ) {
        require(phase == PublicationState.COMPILING || phase == PublicationState.ACTIVATING || phase == PublicationState.INTERRUPTED)
        database
            .query(
                "UPDATE ONLY \$attempt SET state = \$state, updated_at = time::now() WHERE state IN ['checking', 'compiling', 'activating'];",
                mapOf("attempt" to RecordId("publication_attempt", id.value), "state" to phase.storageName()),
            ).take(0)
    }

    override suspend fun blocked(
        id: PublicationId,
        findings: List<Diagnostic>,
    ) {
        database
            .query(
                "UPDATE ONLY \$attempt SET state = 'blocked', findings = \$findings, updated_at = time::now() WHERE state IN ['checking', 'compiling', 'activating'];",
                mapOf(
                    "attempt" to RecordId("publication_attempt", id.value),
                    "findings" to encodeSkir(Serializers.list(Diagnostic.serializer), findings),
                ),
            ).take(0)
    }

    override suspend fun install(
        result: PublishedContent,
        roots: List<PublishedRoot>,
        deadlines: Set<String>,
    ) {
        require(roots.map { it.root } == result.outputs.map { it.reference.root }) { "Each published root needs its record." }
        val unfinished =
            database.inTransaction { transaction ->
                transaction.query("UPDATE publication_attempt SET selected = false WHERE selected = true;").take(0)
                val installed =
                    transaction
                        .query(
                            "UPDATE ONLY \$attempt SET state = 'complete', selected = true, result = \$result, roots = \$roots, " +
                                "updated_at = time::now() " +
                                "WHERE state = 'activating' RETURN VALUE id;",
                            mapOf(
                                "attempt" to RecordId("publication_attempt", result.publication.value),
                                "result" to encodeSkir(PublishedContent.serializer, result),
                                "roots" to encodeSkir(Serializers.list(PublishedRoot.serializer), roots),
                            ),
                        ).take(0)
                check(!installed.isNone && !installed.isNull) { "Publication was not ready for installation" }
                val waiting = transaction.waiting(DeadlineSubscription.PREFIX).keys - deadlines
                check(waiting.isEmpty()) { "Stored values started waiting for an event this publication no longer has" }
                val running = transaction.running(CalendarSubscription.PREFIX).keys - deadlines
                for (prefix in listOf(DeadlineSubscription.PREFIX, CalendarSubscription.PREFIX)) {
                    transaction.forgetDeadlines(prefix, kept = deadlines)
                }
                transaction.selectStoredPublication(result.publication.value, clock.instant())
                running
            }
        for (subscription in unfinished) {
            val event = CalendarSubscription.decode(subscription).entry.resource
            log.warning("The event ${event.value} was removed before a moment that it ran was done, so that moment changed nothing")
        }
    }

    override suspend fun publishedRoots(publication: PublicationId): List<PublishedRoot> =
        decodeSkir(
            Serializers.list(PublishedRoot.serializer),
            database
                .query("SELECT VALUE roots FROM ONLY \$attempt;", mapOf("attempt" to RecordId("publication_attempt", publication.value)))
                .take(0),
        )

    override suspend fun interruptUnfinished() {
        database
            .query(
                "UPDATE publication_attempt SET state = 'interrupted', updated_at = time::now() WHERE state IN ['checking', 'compiling', 'activating'];",
            ).take(0)
    }
}

internal fun PublicationState.storageName(): String =
    when (this) {
        PublicationState.CHECKING -> "checking"
        PublicationState.COMPILING -> "compiling"
        PublicationState.ACTIVATING -> "activating"
        PublicationState.COMPLETE -> "complete"
        is PublicationState.BlockedWrapper -> "blocked"
        PublicationState.INTERRUPTED -> "interrupted"
        else -> unknownVariant(this)
    }

private val TRANSITION_NOTIFICATION_FAILURE = ErrorSlug.of("realm-publication-transition-notification-failed")
