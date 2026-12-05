package com.typewritermc.engine.events.testing

import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.TickEnds
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkObserver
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
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** A Minecraft player's protagonist, named for the test. */
fun protagonist(name: String): Protagonist = Protagonist(PrincipalId("minecraft", name))

/** The work subject of [protagonist], as the engine counts its chains. */
fun subjectOf(protagonist: Protagonist): WorkSubject = WorkSubject(protagonist.principal.kind, protagonist.principal.id)

/**
 * [Chains] on an engine scope whose tasks count in [work], as a host counts a staged engine's. With [ticked] the engine
 * kind ends its ticks only when the test calls [tickEnds]; without, it has no ticks and chains start at once.
 */
class ChainKit(
    ticked: Boolean = true,
) : AutoCloseable {
    val work = InFlightWork()
    private val log = WorkLog(work)
    private val ticks = ManualTicks()
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default.countedIn(work.of(WorkRuntime("engine")), "engine task"))
    val chains = Chains(work.of(WorkRuntime("engine")), scope, if (ticked) ticks else null)

    /** Ends the current tick on the engine kind's thread, as Paper's tick end does. */
    fun tickEnds() = ticks.end()

    /** Waits, on the wall clock, until no running work is left: every chain ran or is parked. */
    suspend fun settled() =
        withContext(Dispatchers.Default) {
            withTimeout(5.seconds) {
                while (work.items.any { it.kind == WorkKind.Running }) delay(1.milliseconds)
            }
        }

    /** The kinds of the items open now that are work of [subject]: its own, and work for every subject. */
    fun open(subject: WorkSubject): List<WorkKind> = work.items.filter { it.subjects?.contains(subject) ?: true }.map { it.kind }

    /** How many items were open for [subject] after each item began or ended, in order. */
    fun history(subject: WorkSubject): List<Int> = log.history(subject)

    override fun close() {
        chains.close()
        scope.cancel()
    }
}

/** An engine kind's ticks that end only when the test calls [end], on the test's thread. */
class ManualTicks : TickEnds {
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    override fun each(ended: () -> Unit): AutoCloseable {
        listeners += ended
        return AutoCloseable { listeners -= ended }
    }

    fun end() = listeners.forEach { it() }
}

/** Keeps, per subject, how many items of its work were open after each begin and end. */
private class WorkLog(
    work: InFlightWork,
) {
    private val open = HashMap<WorkSubject?, Int>()
    private val histories = HashMap<WorkSubject, MutableList<Int>>()

    init {
        work.observe(
            object : WorkObserver {
                override fun began(item: WorkItem) = change(item, +1)

                override fun ended(
                    item: WorkItem,
                    failure: Throwable?,
                ) = change(item, -1)
            },
        )
    }

    @Synchronized
    private fun change(
        item: WorkItem,
        by: Int,
    ) {
        val subjects = item.subjects
        if (subjects == null) {
            open[null] = (open[null] ?: 0) + by
            histories.keys.forEach { record(it) }
        } else {
            subjects.forEach { subject ->
                open[subject] = (open[subject] ?: 0) + by
                record(subject)
            }
        }
    }

    private fun record(subject: WorkSubject) {
        histories.getOrPut(subject) { mutableListOf() } += (open[subject] ?: 0) + (open[null] ?: 0)
    }

    @Synchronized
    fun history(subject: WorkSubject): List<Int> = histories[subject].orEmpty().toList()
}
