package com.typewritermc.engine.events

import com.typewritermc.engine.evidence.OccurrenceEvidence
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.util.concurrent.CopyOnWriteArrayList
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/**
 * When an engine kind's tick ends: Paper at `ServerTickEndEvent`. An engine kind with ticks supplies one, and its parked
 * chains start there; an engine kind without ticks supplies none, and chains start at once.
 */
interface TickEnds {
    /**
     * Whether the calling thread is the one ticks end on, which owns the players. It is known before the first tick, so
     * a decision made inside that tick can already sample them.
     */
    val owned: Boolean

    /** Calls [ended] at the end of every tick from now on, on the thread that ends it, until the handle closes. */
    fun each(ended: () -> Unit): AutoCloseable
}

/**
 * The chains of one engine: every reaction that runs after an occurrence was decided, from its follow ups and after
 * handlers to the starts its links fire. A started chain is parked until its engine kind's tick ends ([TickEnds]), so
 * a chain started in a tick starts at the end of that tick, never inside the platform event that raised it, and a chain
 * that fires itself again runs one hop per tick. A chain remains work of its subject in the host's [work] until its
 * coroutine completes, including time suspended while loading data, so a subject drain waits for the entire handler.
 * Without [TickEnds] a chain starts at once.
 *
 * A chain for a protagonist or one of its sessions is that principal's work; a chain with no subject or an engine
 * subject runs handlers for whoever is present, so it is work of every subject. A start equal to one still parked
 * ([start]'s key) merges into it, so an autoclick in one tick runs its chain once. Each chain runs in its own coroutine
 * on at most [parallelism] workers, so a chain stuck in a slow handler holds up nobody else. A chain that fails is
 * logged and ends.
 */
class Chains(
    private val work: WorkSource,
    scope: CoroutineScope,
    ticks: TickEnds?,
    parallelism: Int = WORKERS,
) : AutoCloseable {
    private val scope = CoroutineScope(scope.coroutineContext + SupervisorJob(scope.coroutineContext[Job]))
    private val dispatcher = (scope.coroutineContext[ContinuationInterceptor] as CoroutineDispatcher).limitedParallelism(parallelism)
    private val parked = ArrayList<Parked>()

    /** Set once [close] dropped the parked chains; a start after it parks nothing, so no work item outlives the engine. */
    private var closed = false
    private val before = CopyOnWriteArrayList<() -> Unit>()
    private val ticking: AutoCloseable? =
        ticks?.each {
            // The chains start even when that work fails: one broken part must not hold up every event.
            try {
                before.forEach { it() }
            } finally {
                pickup()
            }
        }

    /** Whether this engine kind has ticks. */
    val ticked: Boolean get() = ticking != null

    /** Calls [run] at the end of every tick just before the parked chains start, so what it parks starts with them. */
    fun beforeStart(run: () -> Unit): AutoCloseable {
        before += run
        return AutoCloseable { before -= run }
    }

    /**
     * Parks a chain [name] for [subject] that runs [run] in [context] once the tick ends. With a [key] equal to a chain
     * still parked, it merges into that one instead, which then has the causes of both in its [evidence].
     */
    fun start(
        subject: Identity?,
        name: String,
        key: Any? = null,
        context: CoroutineContext = EmptyCoroutineContext,
        evidence: OccurrenceEvidence? = null,
        run: suspend () -> Unit,
    ) {
        val subjects = subject?.workSubjects
        synchronized(parked) {
            if (closed) return
            val equal = if (key == null) null else parked.firstOrNull { it.key == key }
            if (equal != null) {
                // Before the parked one can start, so all it does names every cause.
                if (evidence != null) equal.evidence?.joinedBy(evidence)
                return
            }
            evidence?.record(EvidenceStep.Queued)
            parked += Parked(key, subjects, work.begin("chain $name", subjects), name, context, run, evidence)
        }
        if (ticking == null) pickup()
    }

    /**
     * Starts a chain at once, also inside a tick, for what a worker found out after the tick it belongs to ended. Waiting
     * for the next tick would only make it late.
     */
    fun startNow(
        subject: Identity?,
        name: String,
        run: suspend () -> Unit,
    ) {
        val subjects = subject?.workSubjects
        val chain =
            synchronized(parked) {
                if (closed) return
                Parked(null, subjects, work.begin("chain $name", subjects), name, EmptyCoroutineContext, run)
            }
        chain.launch()
    }

    /** Starts every parked chain: the engine kind's tick ended. */
    private fun pickup() {
        val due = synchronized(parked) { parked.toList().also { parked.clear() } }
        due.forEach { it.launch() }
    }

    private fun Parked.launch() {
        val running = work.begin("running chain $name", subjects)
        try {
            scope
                .launch(dispatcher + context + CoroutineName(name) + (subjects?.let(::WorkSubjects) ?: EmptyCoroutineContext)) {
                    try {
                        run()
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (
                        @Suppress("TooGenericExceptionCaught") failure: Exception,
                    ) {
                        log.log(Level.WARNING, "Chain $name failed and ended.", failure)
                    }
                }.invokeOnCompletion { running.end() }
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Throwable,
        ) {
            running.end()
            throw failure
        } finally {
            item.end()
        }
    }

    /** Drops every parked chain, stops the running ones, and ignores every later start. */
    override fun close() {
        ticking?.close()
        val dropped =
            synchronized(parked) {
                closed = true
                parked.toList().also { parked.clear() }
            }
        dropped.forEach { it.item.end() }
        scope.cancel()
    }

    @Suppress("LongParameterList") // Each is one independent fact of a chain that waits.
    private class Parked(
        val key: Any?,
        val subjects: Set<WorkSubject>?,
        val item: WorkItem,
        val name: String,
        val context: CoroutineContext,
        val run: suspend () -> Unit,
        val evidence: OccurrenceEvidence? = null,
    )

    private companion object {
        /** How many chains run at once at most; the rest wait for a free worker. */
        const val WORKERS = 4

        val log: Logger = Logger.getLogger(Chains::class.java.name)
    }
}

/** Whose work a chain for this subject is: a principal's, or null for every subject. */
internal val Identity.workSubjects: Set<WorkSubject>?
    get() =
        when (this) {
            is Protagonist -> setOf(WorkSubject(principal.kind, principal.id))
            is Session -> setOf(WorkSubject(protagonist.principal.kind, protagonist.principal.id))
            else -> null
        }
