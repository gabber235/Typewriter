package com.typewritermc.realm.checking

import com.typewritermc.authoring.ReadContext
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.Watch
import com.typewritermc.formula.graph.WatchReport
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.counting
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.mainSpan
import kotlinx.coroutines.CompletableJob
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.supervisorScope
import skirout.editor.v1.checking.CheckInstanceId
import skirout.editor.v1.checking.CheckOutcome
import skirout.editor.v1.checking.CheckResult
import skirout.editor.v1.checking.CheckTicket
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.checking.FindingStatus
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RuleId
import skirout.editor.v1.type_catalog.ValueLocation
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

data class CapturedCheckReport(
    val context: ReadContext,
    val catalog: CatalogGeneration,
    val required: Set<CheckInstanceId>,
    val results: List<CheckResult>,
) {
    val complete: Boolean
        get() =
            results.mapTo(linkedSetOf()) { result -> result.ticket.instance } == required &&
                results.all { result -> result.outcome !is CheckOutcome.IncompleteWrapper }
}

/**
 * Owns the realm's check instances and the findings editor clients see, and runs every check as a graph query.
 *
 * One pass per revision owns all scheduling: each change of the view store starts a pass and cancels the one before.
 * A pass watches [CheckFindings] and the discovery beneath it, [SubjectsOf]: it applies the discovery rows that changed
 * since the last pass that applied one, reads the [CheckFound] of each check at a resource whose findings may have
 * changed since the last pass it completed, apart and in parallel, so a stuck check holds back only its own result, and
 * then polls the findings watch, which finds those rows derived. A resource whose discovery did not change keeps the
 * subjects it holds. So a pass costs what the commits since touched, and a run overtaken by a commit is read again, since
 * an overtaken pass takes no poll. No query runs under this runtime's
 * lock. Applying discovery and storing a result both require that the pass's revision is still current, so an
 * overtaken pass changes nothing.
 *
 * Publication uses [evaluateCapture] to evaluate exactly the view it captured, through a fork of the graph. Finding
 * notifications are hints for clients to query state, sent only when what a reader can see changed. Closing cancels
 * and joins every pass, also one blocked in provider code that ignores cancellation.
 */
class RealmCheckRuntime(
    private val views: AuthoringViewStore,
    private val telemetry: ServiceTelemetry,
    dispatcher: CoroutineDispatcher = Dispatchers.Default,
) : AutoCloseable {
    private val lock = Any()
    private val mutableFindingChanges =
        MutableSharedFlow<Unit>(
            extraBufferCapacity = 1,
            onBufferOverflow = BufferOverflow.DROP_OLDEST,
        )

    /** Coalesced hints that published or removed current findings changed. */
    val findingChanges: SharedFlow<Unit> = mutableFindingChanges
    private val scope = CoroutineScope(SupervisorJob() + dispatcher)

    // The collector runs inside install, under the view lock, and does nothing but start a pass.
    private val signals = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    private val running = AtomicReference<Job?>()
    private val started = AtomicBoolean()
    private val closing: CompletableJob = Job()
    private val instances = linkedMapOf<CheckInstanceId, InstanceState>()

    // The subjects each resource root discovered, and the realm wide ones.
    private val groups = hashMapOf<CheckGroup, List<CheckSubject>>()

    // Instances no longer discovered but kept outdated, since their rule's discovery did not finish.
    private val kept = linkedSetOf<CheckInstanceId>()
    private val watch = Watch(CheckFindings)
    private val discovery = Watch(SubjectsOf)
    private var closed = false

    /** Runs every check now, and again on every change of the view store. Returns while the checks run; a second call does nothing. */
    fun start() {
        if (!started.compareAndSet(false, true)) return
        signals.launch {
            views.changes.collect {
                running.getAndSet(scope.launch { runPass() })?.cancel()
            }
        }
    }

    /** Waits until every pass has ended, also an overtaken one blocked in provider code, or until the runtime closes. */
    suspend fun drain() {
        while (!closing.isCompleted) {
            val passes =
                scope.coroutineContext.job.children
                    .toList()
            if (passes.isEmpty()) return
            select {
                closing.onJoin {}
                passes.forEach { pass -> pass.onJoin {} }
            }
        }
    }

    fun findings(): List<FindingSet> =
        synchronized(lock) {
            instances.values.mapNotNull(InstanceState::findings)
        }

    /**
     * Evaluates [view] exactly, whatever has been committed since it was captured: on the live graph, which the check
     * pass keeps checked, while [view] is current, and otherwise on the view's own graph.
     */
    suspend fun evaluateCapture(view: AuthoringView): CapturedCheckReport =
        views.retain(view.readContext).use {
            views.counting(GraphOperation.CAPTURE_EVALUATION) { work -> view.answers.reading(view, work) { evaluate(view, it) } }
        }

    private fun evaluate(
        view: AuthoringView,
        reads: RealmReads,
    ): CapturedCheckReport {
        val found =
            reads.read(CheckFindings.rows()).values.flatMap { it.entries.map { (id, found) -> id to found } } +
                reads.read(RealmSubjects).subjects.map { it.id to reads.read(CheckFound(it.id)) }
        return CapturedCheckReport(
            view.readContext,
            view.catalog.generation,
            found.mapTo(linkedSetOf()) { it.first },
            found.map { it.second.toCheckResult() },
        )
    }

    override fun close() {
        signals.cancel()
        synchronized(lock) {
            if (closed) return
            closed = true
            instances.clear()
            groups.clear()
            kept.clear()
        }
        closing.complete()
        scope.cancel()
        // Waits for provider code that ignores cancellation, so none of it outlives the view store.
        runBlocking { scope.coroutineContext.job.join() }
    }

    /**
     * Runs one pass on its own span. A pass that fails, as when saved authoring cannot be read again, records the
     * failure there and leaves the findings it could not refresh outdated; the next change retries it.
     */
    private suspend fun runPass() {
        runCatching { telemetry.mainSpan("realm.checks.pass", PASS_FAILED) { settle() } }.onFailure { failure ->
            failure.rethrowExceptional()
            synchronized(lock) { instances.values.forEach(InstanceState::markOutdated) }
        }
    }

    private suspend fun settle() = views.counting(GraphOperation.CHECK_PASS) { work -> settle(work) }

    private suspend fun settle(work: GraphWork) {
        views.pin(work).use { pinned ->
            val reads = pinned.reads
            val subjects =
                try {
                    val candidates = watch.candidates(reads)
                    val realm = reads.read(RealmSubjects)
                    var applied = false
                    discovery.poll(reads) { report -> reconcile(report, realm, reads.revision).also { applied = it } }
                    if (!applied) return
                    synchronized(lock) {
                        val roots =
                            if (candidates.whole) {
                                groups.keys.filterIsInstance<CheckGroup.Root>()
                            } else {
                                candidates.keys.map(
                                    CheckGroup::Root,
                                )
                            }
                        roots.flatMap { groups[it].orEmpty() } + realm.subjects
                    }
                } catch (_: StaleRevision) {
                    return
                }
            supervisorScope {
                subjects.forEach { subject ->
                    launch { runOne(subject, reads, pinned.view) }
                }
            }
            try {
                watch.poll(reads) { synchronized(lock) { !closed && reads.revision == views.graph.revision } }
            } catch (_: StaleRevision) {
                return
            }
        }
    }

    private fun runOne(
        subject: CheckSubject,
        reads: RealmReads,
        view: AuthoringView,
    ) {
        val found =
            runCatching { reads.read(CheckFound(subject.id)) }.getOrElse { failure ->
                // The next pass reads an overtaken run again.
                if (failure is StaleRevision) return
                failure.rethrowExceptional()
                Found(subject.failedRun(CheckTicket(instance = subject.id, catalog = view.catalog.generation), failure), emptyList())
            }
        val next = found.toFindingSet(FindingStatus.CURRENT)
        val changed =
            synchronized(lock) {
                if (closed || reads.revision != views.graph.revision) return
                val state = instances[subject.id] ?: return
                if (state.findings == next) return
                state.findings = next
                true
            }
        if (changed) mutableFindingChanges.tryEmit(Unit)
    }

    /**
     * Applies at [revision] what the discovery [report] found at each resource root, and what the realm wide [realm]
     * discovery found: adds new instances and removes those that are gone, keeping outdated the ones a rule whose
     * discovery did not finish no longer found, until it finishes again. A whole report also empties every root it does
     * not list. False once a newer revision exists.
     */
    private fun reconcile(
        report: WatchReport<ValueLocation, Discovered>,
        realm: SubjectDiscovery,
        revision: Long,
    ): Boolean {
        val removed =
            synchronized(lock) {
                if (closed || revision != views.graph.revision) return false
                val discovered =
                    when (report) {
                        is WatchReport.Changed -> {
                            report.rows.mapValues { (_, row) -> row?.subjects.orEmpty() }
                        }

                        is WatchReport.Whole -> {
                            groups.keys.filterIsInstance<CheckGroup.Root>().associate { it.at to emptyList<CheckSubject>() } +
                                report.rows.mapValues { (_, row) -> row.subjects }
                        }
                    }
                val removed = mutableListOf<CheckInstanceId>()
                val incomplete = realm.incompleteRules
                val finished = kept.filter { it.rule !in incomplete }
                kept -= finished.toSet()
                finished.forEach { id -> instances.remove(id)?.let { removed += id } }
                discovered.forEach { (root, subjects) -> removed += regroup(CheckGroup.Root(root), subjects, incomplete) }
                removed += regroup(CheckGroup.Realm, realm.subjects, incomplete)
                removed
            }
        if (removed.isNotEmpty()) mutableFindingChanges.tryEmit(Unit)
        return true
    }

    /**
     * Makes [subjects] the instances of [group] and returns the ones it removed: an instance the group no longer finds
     * is kept outdated while its rule is in [incomplete], and removed otherwise. Called under the lock.
     */
    private fun regroup(
        group: CheckGroup,
        subjects: List<CheckSubject>,
        incomplete: Set<RuleId>,
    ): List<CheckInstanceId> {
        val removed = mutableListOf<CheckInstanceId>()
        val now = subjects.mapTo(linkedSetOf(), CheckSubject::id)
        (groups[group].orEmpty().map(CheckSubject::id) - now).forEach { id ->
            if (id.rule in incomplete) {
                kept += id
                instances[id]?.markOutdated()
            } else if (instances.remove(id) != null) {
                removed += id
            }
        }
        kept -= now
        now.forEach { id -> instances.getOrPut(id) { InstanceState() } }
        if (subjects.isEmpty()) groups.remove(group) else groups[group] = subjects
        return removed
    }

    private companion object {
        val PASS_FAILED = ErrorSlug.of("realm-check-pass-failed")
    }

    /** What discovered a group of check instances: one resource root, or the realm wide discovery. */
    private sealed interface CheckGroup {
        data class Root(
            val at: ValueLocation,
        ) : CheckGroup

        data object Realm : CheckGroup
    }

    private class InstanceState(
        var findings: FindingSet? = null,
    ) {
        fun markOutdated() {
            findings = findings?.copy(status = FindingStatus.OUTDATED)
        }
    }
}
