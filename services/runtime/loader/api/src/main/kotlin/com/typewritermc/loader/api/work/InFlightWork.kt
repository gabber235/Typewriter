package com.typewritermc.loader.api.work

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext

/**
 * The work in flight in the runtimes of one host: every task an engine's dispatcher runs, and every outbound operation
 * a runtime makes through the host's messaging and shared artifacts, from its start until its result is back with
 * its caller. The loader's artifact host exports [count] as the gauge `typewriter.work.in_flight` and drains the work,
 * for at most its configured bound, before it closes its runtimes; before a rollout activates a candidate it drains
 * only the work of the runtimes that leave. Either drain logs the [items] still in flight when the bound runs out. A
 * stepped game test starts no tick while work a tick caused still runs.
 *
 * The host hands each runtime it stages only the [RuntimeWork] [of] that runtime, so every item the runtime begins
 * carries it as [WorkItem.runtime]; only the host counts, lists and observes its work, and a drain picks a runtime's
 * items by that field.
 *
 * Each item costs one insert into and one removal from a concurrent set, which is what lets a drain name what still
 * runs. Item events reach observers only while one is attached; an observer hears the end of exactly the items it
 * heard begin, before [count] drops. Any thread may begin, end and observe.
 */
class InFlightWork : WorkSource {
    private val running: MutableSet<WorkItem> = ConcurrentHashMap.newKeySet()
    private val observers = CopyOnWriteArrayList<WorkObserver>()

    /** The work [runtime] begins in this host. */
    fun of(runtime: WorkRuntime): RuntimeWork = RuntimeWork(this, runtime)

    /** How many items run now, in every runtime and in the host itself. */
    val count: Int get() = running.size

    /**
     * The items that run now, in every runtime and in the host itself, in no particular order. The copy goes through
     * the set's own snapshot, since `toList` reads the size first and fails when an item ends in between.
     */
    val items: List<WorkItem> get() = ArrayList(running)

    /**
     * Item [name] of the host's own work for [subjects] (null: for every subject), of [kind], begins now and stays in
     * flight until [WorkItem.end].
     */
    override fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
        kind: WorkKind,
    ): WorkItem = begin(name, subjects, kind, null)

    internal fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
        kind: WorkKind,
        runtime: WorkRuntime?,
    ): WorkItem {
        val heard = if (observers.isEmpty()) emptyList() else observers.toList()
        val item = WorkItem(this, name, subjects, kind, runtime, heard)
        running += item
        heard.forEach { it.began(item) }
        return item
    }

    /** [observer] hears every item that begins from now on, until the returned handle closes. */
    fun observe(observer: WorkObserver): AutoCloseable {
        observers += observer
        return AutoCloseable { observers -= observer }
    }

    internal fun ended(
        item: WorkItem,
        failure: Throwable?,
    ) {
        // Observers hear the end before the count drops, so a count of zero means every end was heard; an observer
        // that throws still lets it drop, so a drain never waits on an item that ended.
        try {
            item.heard.forEach { it.ended(item, failure) }
        } finally {
            running -= item
        }
    }
}

/**
 * Where items of a host's [InFlightWork] begin: the host's own work ([InFlightWork] itself), or one runtime's
 * ([RuntimeWork]). Whatever counts work, a dispatcher or an outbound operation, begins its items here, for the
 * subjects ([WorkSubjects]) and of the kind ([workKind], a stimulus under [DeliversStimulus]) of the coroutine whose
 * work it counts.
 */
interface WorkSource {
    /**
     * Item [name] for [subjects] (null: for every subject), of [kind], begins now and stays in flight until
     * [WorkItem.end]. Work runs unless it says it is [WorkKind.Parked].
     */
    fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
        kind: WorkKind = WorkKind.Running,
    ): WorkItem
}

/**
 * Whether an item of [InFlightWork] runs now, waits for its engine kind's next pickup, or delivers a stimulus. All are in
 * flight: a drain waits for all and the gauge counts all, so a count of zero means every reaction is done.
 */
enum class WorkKind {
    /** The item runs or will run without waiting on anything the host steps: it holds back a stepped game tick. */
    Running,

    /**
     * The item waits for its engine kind's pickup, such as a chain parked until its tick ends: it holds no tick, since
     * the tick is what it waits for, and it never hangs, yet its subjects are not quiet until it ends. Whatever runs it
     * begins its running work before the parked item ends, so its subjects are never quiet in between.
     */
    Parked,

    /**
     * The item delivers a stimulus to its subjects, such as a content apply from the start of the delivery pass that
     * fetches it, or the change notice's arrival when one woke it, until the engine runs the content: it holds back a stepped game tick as running work does, with a longer limit before a host
     * reports it hung, since a stimulus waits on the network and on whole publications.
     */
    Stimulus,
}

/**
 * The work one [runtime] begins in its host's [InFlightWork]: every item it begins carries [runtime]. It reads nothing
 * back, since the host's count and items span every runtime.
 */
class RuntimeWork internal constructor(
    private val host: InFlightWork,
    val runtime: WorkRuntime,
) : WorkSource {
    /** Item [name] for [subjects] (null: for every subject), of [kind], begins now in [runtime] and stays in flight until [WorkItem.end]. */
    override fun begin(
        name: String,
        subjects: Set<WorkSubject>?,
        kind: WorkKind,
    ): WorkItem = host.begin(name, subjects, kind, runtime)
}

/**
 * One item of [InFlightWork]: [name] says what runs, [subjects] for whom (null for every subject), [kind] whether it
 * runs or waits for a pickup, and [runtime] in which runtime (null for the host's own work).
 */
class WorkItem internal constructor(
    private val work: InFlightWork,
    val name: String,
    val subjects: Set<WorkSubject>?,
    val kind: WorkKind,
    val runtime: WorkRuntime?,
    internal val heard: List<WorkObserver>,
) {
    private val done = AtomicBoolean()

    /** The item ended; ending it again does nothing. */
    fun end() = finish(null)

    /** The item ended without its effect: its outbound operation failed with [cause]. Ending it again does nothing. */
    fun failed(cause: Throwable) = finish(cause)

    private fun finish(failure: Throwable?) {
        if (done.compareAndSet(false, true)) work.ended(this, failure)
    }

    override fun toString(): String =
        "$name for ${subjects ?: "every subject"} (${kind.name.lowercase()})" + (runtime?.let { " in $it" } ?: "")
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

/** Hears the items of [InFlightWork] while attached. Called on the thread that begins or ends the item; keep it short. */
interface WorkObserver {
    fun began(item: WorkItem)

    /** [item] ended; [failure] is why it ended without its effect, null when it ran to its end. */
    fun ended(
        item: WorkItem,
        failure: Throwable?,
    )
}

/** Whom work is for: a principal, `minecraft` and a player's UUID for a Minecraft player. */
data class WorkSubject(
    val kind: String,
    val id: String,
)

/**
 * The subjects of the work running in a coroutine and its children. Work without it is for every subject. Where it
 * is set decides only whom a stalled or failed item is reported to, never whether work counts.
 */
class WorkSubjects(
    val subjects: Set<WorkSubject>,
) : AbstractCoroutineContextElement(WorkSubjects) {
    companion object Key : CoroutineContext.Key<WorkSubjects>

    override fun toString(): String = "WorkSubjects($subjects)"
}

/**
 * Marks a coroutine and its children as delivering a stimulus: whatever counts work by construction, the engine's
 * dispatcher and the host's outbound operations, begins each item for it as [WorkKind.Stimulus] instead of
 * [WorkKind.Running]. [WorkSubjects] says for whom work counts; this says as what. Only the code that owns a stimulus
 * item sets it, for exactly the block that item spans; work launched elsewhere, such as on an engine's scope, does not
 * carry it.
 */
object DeliversStimulus : AbstractCoroutineContextElement(DeliversStimulus.Key) {
    /** The key [DeliversStimulus] is found under in a coroutine context. */
    object Key : CoroutineContext.Key<DeliversStimulus>

    override fun toString(): String = "DeliversStimulus"
}

/** The kind work begins as in a coroutine of this context: [WorkKind.Stimulus] under [DeliversStimulus], else running. */
val CoroutineContext.workKind: WorkKind get() = if (this[DeliversStimulus.Key] != null) WorkKind.Stimulus else WorkKind.Running
