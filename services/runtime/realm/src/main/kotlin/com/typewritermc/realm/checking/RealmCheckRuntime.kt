package com.typewritermc.realm.checking

import com.typewritermc.authoring.ReadContext
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.Watch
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
 * A pass watches [CheckFindings]: it rediscovers the resources whose findings may have changed since the last pass it
 * completed, reads each of their checks' [CheckFound] apart, in parallel, so a stuck check holds back only its own
 * result, and then polls the watch, which finds those rows derived. So a pass costs what the commits since touched, and
 * a run overtaken by a commit is read again, since an overtaken pass takes no poll. No query runs under this runtime's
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

    // The instances each resource root discovered, and the realm wide ones.
    private val groups = hashMapOf<CheckGroup, Set<CheckInstanceId>>()

    // Instances no longer discovered but kept outdated, since their rule's discovery did not finish.
    private val kept = linkedSetOf<CheckInstanceId>()
    private val watch = Watch(CheckFindings)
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

    /** Evaluates [view] exactly, whatever has been committed since it was captured. */
    suspend fun evaluateCapture(view: AuthoringView): CapturedCheckReport =
        views.retain(view.readContext).use {
            views.counting(GraphOperation.CAPTURE_EVALUATION) { work -> evaluate(view, views.forkAt(view).pin(work)) }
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
            val (discovered, realm) =
                try {
                    watch.candidates(reads).let { candidates ->
                        // Every row may have changed: a resource root that holds no row now lost its instances.
                        val gone =
                            if (candidates.whole) {
                                synchronized(lock) { groups.keys.filterIsInstance<CheckGroup.Root>().map(CheckGroup.Root::at) }
                            } else {
                                emptyList()
                            }
                        (gone + candidates.keys).associateWith { reads.read(SubjectsOf.row(it))?.subjects.orEmpty() }
                    } to reads.read(RealmSubjects)
                } catch (_: StaleRevision) {
                    return
                }
            if (!reconcile(discovered, realm, reads.revision)) return
            supervisorScope {
                (discovered.values.flatten() + realm.subjects).forEach { subject ->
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
     * Applies at [revision] what each resource root of [discovered] and the realm wide [realm] discovery found: adds new
     * instances and removes those that are gone, keeping outdated the ones a rule whose discovery did not finish no
     * longer found, until it finishes again. False once a newer revision exists.
     */
    private fun reconcile(
        discovered: Map<ValueLocation, List<CheckSubject>>,
        realm: SubjectDiscovery,
        revision: Long,
    ): Boolean {
        val removed =
            synchronized(lock) {
                if (closed || revision != views.graph.revision) return false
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
        (groups[group].orEmpty() - now).forEach { id ->
            if (id.rule in incomplete) {
                kept += id
                instances[id]?.markOutdated()
            } else if (instances.remove(id) != null) {
                removed += id
            }
        }
        kept -= now
        now.forEach { id -> instances.getOrPut(id) { InstanceState() } }
        if (now.isEmpty()) groups.remove(group) else groups[group] = now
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
