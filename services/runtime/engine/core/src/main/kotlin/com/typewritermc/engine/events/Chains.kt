package com.typewritermc.engine.events

import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkKind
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
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/**
 * When an engine kind's tick ends: Paper at `ServerTickEndEvent`. An engine kind with ticks supplies one, and its parked
 * chains start there; an engine kind without ticks supplies none, and chains start at once.
 */
fun interface TickEnds {
    /** Calls [ended] at the end of every tick from now on, on the thread that ends it, until the handle closes. */
    fun each(ended: () -> Unit): AutoCloseable
}

/**
 * The chains of one engine: every reaction that runs after an occurrence was decided, from its follow ups and after
 * handlers to the starts its links fire. A started chain is parked until its engine kind's tick ends ([TickEnds]), as
 * unfinished work of its subject in the host's [work]: a parked item holds no tick, since the tick is what it waits for,
 * yet its subject is not quiet until the chain ran. At the tick end each parked chain's coroutine is dispatched, which
 * begins its running work on the engine's counted dispatcher, before its parked item ends, so its subject is never
 * quiet in between; a chain it starts parks before it ends, so a subject's count reaches zero only when the whole
 * reaction is done. Without [TickEnds] a chain starts at once.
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
    private val ticking: AutoCloseable? = ticks?.each(::pickup)

    /**
     * Parks a chain [name] for [subject] that runs [run] in [context] once the tick ends. With a [key] equal to a chain
     * still parked, it merges into that one instead.
     */
    fun start(
        subject: Identity?,
        name: String,
        key: Any? = null,
        context: CoroutineContext = EmptyCoroutineContext,
        run: suspend () -> Unit,
    ) {
        val subjects = subject?.workSubjects
        synchronized(parked) {
            if (key != null && parked.any { it.key == key }) return
            parked += Parked(key, subjects, work.begin("chain $name", subjects, WorkKind.Parked), name, context, run)
        }
        if (ticking == null) pickup()
    }

    /** Starts every parked chain: the engine kind's tick ended. */
    private fun pickup() {
        val due = synchronized(parked) { parked.toList().also { parked.clear() } }
        due.forEach { it.launch() }
    }

    private fun Parked.launch() {
        try {
            scope.launch(dispatcher + context + CoroutineName(name) + (subjects?.let(::WorkSubjects) ?: EmptyCoroutineContext)) {
                try {
                    run()
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (
                    @Suppress("TooGenericExceptionCaught") failure: Exception,
                ) {
                    log.log(Level.WARNING, "Chain $name failed and ended.", failure)
                }
            }
        } finally {
            // The launch dispatched the chain, which began its running work, so the subject stays busy.
            item.end()
        }
    }

    /** Wipes [protagonist], as between game tests: the chains parked only for it are dropped. */
    fun wipe(protagonist: Protagonist) {
        val subjects = protagonist.workSubjects
        val dropped =
            synchronized(parked) {
                parked.filter { it.subjects == subjects }.also { parked.removeAll(it) }
            }
        dropped.forEach { it.item.end() }
    }

    /** Drops every parked chain and stops the running ones. */
    override fun close() {
        ticking?.close()
        val dropped = synchronized(parked) { parked.toList().also { parked.clear() } }
        dropped.forEach { it.item.end() }
        scope.cancel()
    }

    private class Parked(
        val key: Any?,
        val subjects: Set<WorkSubject>?,
        val item: WorkItem,
        val name: String,
        val context: CoroutineContext,
        val run: suspend () -> Unit,
    )

    private companion object {
        /** How many chains run at once at most; the rest wait for a free worker. */
        const val WORKERS = 4

        val log: Logger = Logger.getLogger(Chains::class.java.name)
    }
}

/** Whose work a chain for this subject is: a principal's, or null for every subject. */
private val Identity.workSubjects: Set<WorkSubject>?
    get() =
        when (this) {
            is Protagonist -> setOf(WorkSubject(principal.kind, principal.id))
            is Session -> setOf(WorkSubject(protagonist.principal.kind, protagonist.principal.id))
            is Engine -> null
        }
