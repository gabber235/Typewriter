package com.typewritermc.loader.api.work

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * The work in flight in the runtimes of one host: every task an engine's dispatcher runs, and every outbound operation
 * a runtime makes through the host's messaging and shared artifacts, from its start until its result is back with
 * its caller. The loader's artifact host exports [count] as the gauge `typewriter.work.in_flight` and drains the work,
 * for at most its configured bound, before it closes its runtimes; before a rollout activates a candidate it drains
 * only the work of the runtimes that leave. Either drain logs the [items] still in flight when the bound runs out.
 *
 * The host hands each runtime it stages only the [RuntimeWork] [of] that runtime, so every item the runtime begins
 * carries it as [WorkItem.runtime]; only the host counts and lists its work, and a drain picks a runtime's items by
 * that field.
 *
 * Each item costs one insert into and one removal from a concurrent set, which is what lets a drain name what still
 * runs. Any thread may begin and end items.
 */
class InFlightWork : WorkSource {
    private val running: MutableSet<WorkItem> = ConcurrentHashMap.newKeySet()

    /** The work [runtime] begins in this host. */
    fun of(runtime: WorkRuntime): RuntimeWork = RuntimeWork(this, runtime)

    /** How many items run now, in every runtime and in the host itself. */
    val count: Int get() = running.size

    /**
     * The items that run now, in every runtime and in the host itself, in no particular order. Copied through the set's
     * own snapshot: an item that ends while it is copied is simply left out.
     */
    val items: List<WorkItem> get() = ArrayList(running)

    /** Item [name] of the host's own work for [subjects] (null: for every subject) begins now and runs until [WorkItem.end]. */
    override fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
    ): WorkItem = begin(name, subjects, null)

    internal fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
        runtime: WorkRuntime?,
    ): WorkItem = WorkItem(this, name, subjects, runtime).also { running += it }

    internal fun ended(item: WorkItem) {
        running -= item
    }
}

/**
 * Where items of a host's [InFlightWork] begin: the host's own work ([InFlightWork] itself), or one runtime's
 * ([RuntimeWork]). Whatever counts work, a dispatcher or an outbound operation, begins its items here.
 */
interface WorkSource {
    /** Item [name] for [subjects] (null: for every subject) begins now and runs until [WorkItem.end]. */
    fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
    ): WorkItem
}

/**
 * The work one [runtime] begins in its host's [InFlightWork]. Every item it begins carries [runtime].
 * A subject barrier observes only this runtime's matching items, while host drains still span every runtime.
 */
class RuntimeWork internal constructor(
    private val host: InFlightWork,
    val runtime: WorkRuntime,
) : WorkSource {
    /** Item [name] for [subjects] (null: for every subject) begins now in [runtime] and runs until [WorkItem.end]. */
    override fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
    ): WorkItem = host.begin(name, subjects, runtime)

    /**
     * Waits for this runtime's prior work for [subjects]. The waiter runs uncounted, so it never waits on its own
     * dispatcher task. Call before beginning the reset's own work. A stalled item is reported with its owner and name.
     * The timeout and polling interval only observe work. Counting them would make the barrier wait for itself.
     */
    @Suppress("ForbiddenMethodCall/loaderWaits")
    suspend fun awaitIdle(
        subjects: Set<WorkSubject>,
        bound: Duration = 10.seconds,
    ) = withContext(currentCoroutineContext().barrierDispatcher()) {
        require(bound.isPositive() && bound.isFinite())

        fun waitingFor() =
            host.items.filter { item ->
                item.runtime === runtime && subjects.isNotEmpty() &&
                    (item.subjects == null || item.subjects.any { it in subjects })
            }
        withTimeoutOrNull(bound) {
            while (waitingFor().isNotEmpty()) delay(1.milliseconds)
        }
        val remaining = waitingFor()
        check(remaining.isEmpty()) {
            "Work for $subjects did not finish within $bound: ${remaining.joinToString()}"
        }
    }
}

/**
 * One item of [InFlightWork]: [name] says what runs, [subjects] for whom (null for every subject), and [runtime] in
 * which runtime (null for the host's own work).
 */
class WorkItem internal constructor(
    private val work: InFlightWork,
    val name: String,
    val subjects: Set<WorkSubject>?,
    val runtime: WorkRuntime?,
) {
    private val done = AtomicBoolean()

    /** The item ended, with or without its effect; ending it again does nothing. */
    fun end() {
        if (done.compareAndSet(false, true)) work.ended(this)
    }

    override fun toString(): String = "$name for ${subjects ?: "every subject"}" + (runtime?.let { " in $it" } ?: "")
}

/**
 * One runtime a host staged, named by [name]. Two stagings are two runtimes even under one name, as a baseline and the
 * candidate replacing it are, so a runtime equals only itself.
 */
class WorkRuntime(
    val name: String,
) {
    override fun toString(): String = name
}

/** Whom work is for: a principal, `minecraft` and a player's UUID for a Minecraft player. */
data class WorkSubject(
    val kind: String,
    val id: String,
)

/**
 * The subjects of the work running in a coroutine and its children. Work without it is for every subject. Where it
 * is set decides only whom a drain names a stalled item for, never whether work counts.
 */
class WorkSubjects(
    val subjects: Set<WorkSubject>,
) : AbstractCoroutineContextElement(WorkSubjects) {
    companion object Key : CoroutineContext.Key<WorkSubjects>

    override fun toString(): String = "WorkSubjects($subjects)"
}
