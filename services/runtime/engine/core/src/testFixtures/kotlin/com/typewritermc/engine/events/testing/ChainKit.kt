package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.TickEnds
import com.typewritermc.identity.Protagonist
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.countedIn
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** The work subject of [protagonist], as the engine counts its chains. */
fun subjectOf(protagonist: Protagonist): WorkSubject = WorkSubject(protagonist.principal.kind, protagonist.principal.id)

/**
 * [Chains] on an engine scope whose tasks count in [work], as a host counts a staged engine's. With [ticked] the engine
 * kind ends its ticks only when the test calls [tickEnds]; without, it has no ticks and chains start at once. Every chain
 * runs in [context], where an engine puts what takes its stored writes, and at most [workers] of them run at once.
 */
class ChainKit(
    ticked: Boolean = true,
    context: CoroutineContext = EmptyCoroutineContext,
    workers: Int = 4,
) : AutoCloseable {
    val work = InFlightWork()

    /** The ticks of this engine kind, or null when it has none. */
    val ticks: ManualTicks? = if (ticked) ManualTicks() else null
    val runtime = work.of(WorkRuntime("engine"))
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default.countedIn(runtime, "engine task") + context)
    val chains = Chains(runtime, scope, ticks, workers)

    /** Ends the current tick on the engine kind's thread, as Paper's tick end does. */
    fun tickEnds() = checkNotNull(ticks) { "This engine kind has no ticks." }.end()

    /** Waits, on the wall clock, until no engine task is left: every chain ran or is parked. */
    suspend fun settled() =
        withContext(Dispatchers.Default) {
            withTimeout(5.seconds) {
                while (work.items.any { !it.name.startsWith(PARKED) }) delay(1.milliseconds)
            }
        }

    /** The names of the chains parked now that are work of [subject]: its own, and work for every subject. */
    fun parked(subject: WorkSubject): List<String> =
        work.items
            .filter { it.name.startsWith(PARKED) && it.subjects?.contains(subject) ?: true }
            .map { it.name.removePrefix(PARKED) }

    override fun close() {
        chains.close()
        scope.cancel()
    }

    private companion object {
        /** What the work item of a parked chain is named before the chain's own name. */
        const val PARKED = "chain "
    }
}

/** An engine kind's ticks that end only when the test calls [end]. The test's thread owns the players in [end] and [owning]. */
class ManualTicks : TickEnds {
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private val owner = ThreadLocal.withInitial { false }

    override val owned: Boolean get() = owner.get()

    override fun each(ended: () -> Unit): AutoCloseable {
        listeners += ended
        return AutoCloseable { listeners -= ended }
    }

    fun end() = owning { listeners.forEach { it() } }

    /** Runs [block] as the platform does inside a tick, on the thread that owns the players. */
    fun <T> owning(block: () -> T): T {
        val outer = owner.get()
        owner.set(true)
        return try {
            block()
        } finally {
            owner.set(outer)
        }
    }
}

/** Waits, on the wall clock, until this thread waits for a lock somebody else has, or is done. */
suspend fun Thread.awaitBlockedOrEnded() =
    withContext(Dispatchers.Default) {
        withTimeout(10.seconds) { while (state != Thread.State.BLOCKED && isAlive) delay(1.milliseconds) }
    }
