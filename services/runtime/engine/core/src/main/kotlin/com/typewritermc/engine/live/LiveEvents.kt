package com.typewritermc.engine.live

import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.EventBindings
import com.typewritermc.engine.events.couldRun
import com.typewritermc.engine.values.Arrival
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.engine.values.answerOf
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.Because
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.transition
import kotlin.reflect.KClass
import kotlin.reflect.KType

/**
 * Tells handlers on `Added`, `Changed` and `Removed` of live values what changed, at most once per tick and value.
 *
 * It watches the values some handler could run for, and compares each settled answer with the one before. Who else reads
 * a value never matters here, so a new reader cannot look like a change. A value that starts or stops being watched, by
 * a join, a quit or a publication, is told with [Because.Tracking]; one still loading keeps its last answer.
 */
internal class LiveEvents(
    private val graph: EngineGraph,
    plans: List<HandlerPlan<*>>,
    shapes: List<LiveShape<*>>,
    bindings: EventBindings,
    eventShapes: EventShapes,
    private val fire: (Event) -> Unit,
) : AutoCloseable {
    private val watched =
        plans.mapNotNull { plan ->
            val declaration = plan.liveSubscription ?: return@mapNotNull null
            shapes.firstOrNull { it.declaration == declaration }?.let { shape -> LivePlan(plan, shape) }
        }
    private val query = WatchedValues(watched, bindings, eventShapes)
    private val observing = if (watched.isEmpty()) null else graph.observe(query)

    private var answers: Map<Identity, Map<LiveKey<*>, Watched>> = emptyMap()

    /** The last answer told of each value, and when everyone it names had come. */
    private val seen = HashMap<LiveKey<*>, Told>()

    /** Tells what changed since the last call. Only the worker that works out live values calls it. */
    fun settle() {
        if (observing == null) return
        val before = answers
        val now = graph.read(query)
        if (now === before) return
        answers = now
        (before.keys + now.keys).forEach { subject ->
            val earlier = before[subject].orEmpty()
            val later = now[subject].orEmpty()
            if (earlier === later) return@forEach
            (earlier.keys - later.keys).forEach { move(it, Told(LiveAnswer.Absent(Because.Tracking), emptyList())) }
            later.forEach { (key, watched) -> follow(key, watched) }
        }
    }

    /** Someone who left and came back is followed anew, also when the new value equals the old one or is not known yet. */
    private fun follow(
        key: LiveKey<*>,
        watched: Watched,
    ) {
        if (seen[key]?.arrivals.let { it != null && it != watched.arrivals }) {
            move(key, Told(LiveAnswer.Absent(Because.Tracking), watched.arrivals))
        }
        if (watched.answer is RuleAnswer.Ready) move(key, Told(watched.answer.value, watched.arrivals))
    }

    private fun move(
        key: LiveKey<*>,
        told: Told,
    ) {
        val answer = told.answer
        val previous = seen[key]?.answer ?: LiveAnswer.Absent(Because.Tracking)
        if (answer == LiveAnswer.Absent(Because.Tracking)) seen -= key else seen[key] = told
        val because = ((answer as? LiveAnswer.Absent) ?: (previous as? LiveAnswer.Absent))?.because ?: Because.Value
        StoredSubscription(key.declaration)
            .transition(key.owner, (previous as? LiveAnswer.Present)?.value, (answer as? LiveAnswer.Present)?.value, because)
            ?.let(fire)
    }

    override fun close() {
        observing?.close()
    }
}

/** What a watched value is now, and when everyone it names came. */
private data class Watched(
    val answer: RuleAnswer<LiveAnswer<Live>>,
    val arrivals: List<Long?>,
)

private class Told(
    val answer: LiveAnswer<Live>,
    val arrivals: List<Long?>,
)

/** A handler on the lifecycle of the live type [shape] describes. */
internal data class LivePlan(
    val plan: HandlerPlan<*>,
    val shape: LiveShape<*>,
)

/** The declaration a handler on a value's lifecycle subscribes to, or null for any other handler. */
private val HandlerPlan<*>.liveSubscription: String?
    get() = ((subscription as? HandlerSubscription.Object)?.instance as? StoredSubscription)?.declaration

/** The answers of every watched value by the subject it is watched for. An unchanged subject keeps its map. */
private data class WatchedValues(
    val plans: List<LivePlan>,
    val bindings: EventBindings,
    val shapes: EventShapes,
) : Query<EngineState, Map<Identity, Map<LiveKey<*>, Watched>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Identity, Map<LiveKey<*>, Watched>> =
        (reads.read(HeldSubjects) + reads.read(ThisEngine)).associateWith { reads.read(WatchedOf(it, plans, bindings, shapes)) }
}

private data class WatchedOf(
    val subject: Identity,
    val plans: List<LivePlan>,
    val bindings: EventBindings,
    val shapes: EventShapes,
) : Query<EngineState, Map<LiveKey<*>, Watched>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<LiveKey<*>, Watched> =
        plans
            .filter {
                it.shape.inputs
                    .first()
                    .accepts(subject)
            }.filter { (plan) ->
                plan.couldRun(plan.event, subject, shapes[plan.event], bindings, plan.liveSubscription?.let(::StoredSubscription))
            }.flatMapTo(linkedSetOf()) { it.keys(subject) }
            .associateWith { key ->
                Watched(answerOf { reads.read(LiveValue(key)) }, key.identities.values.map { reads.read(Arrival(it)) })
            }

    /** The values of [subject] this handler could run for: every combination of its other keys. */
    context(reads: QueryReads<EngineState>)
    private fun LivePlan.keys(subject: Identity): List<LiveKey<Live>> {
        var combinations = listOf(emptyMap<String, Identity>())
        shape.inputs.forEachIndexed { index, input ->
            val candidates = if (index == 0) listOf(subject) else others(input, subject)
            combinations = combinations.flatMap { earlier -> candidates.map { earlier + (input.name to it) } }
        }
        return combinations.map { LiveKey(shape.declaration, it) }
    }

    context(reads: QueryReads<EngineState>)
    private fun LivePlan.others(
        input: RuleInput,
        subject: Identity,
    ): List<Identity> {
        val entry = input.type.entryClass ?: return (reads.read(HeldSubjects) + reads.read(ThisEngine)).filter { input.accepts(it) }
        val candidate = plan.params.firstOrNull { it is Param.Candidate && shape.entryKey(it) == input.name } as Param.Candidate?
        return reads
            .read(EntriesOf(candidate?.entry ?: entry, null))
            .map { it.id }
            .filter { id -> (answerOf { reads.read(AppliesTo(id, subject)) } as? RuleAnswer.Ready)?.value != false }
    }
}

/** The live value a lifecycle event is about, with the shape that names its keys. */
internal class LiveSubject private constructor(
    private val shape: LiveShape<*>,
    private val key: LiveKey<*>,
) {
    /** Whether [id] is the entry this value names, or the value names no entry [param] could be. */
    fun names(
        id: ResourceIdentity<*>,
        param: Param.Candidate,
    ): Boolean {
        val name = shape.entryKey(param) ?: return true
        return key.identities[name] == id
    }

    companion object {
        @Suppress("UNCHECKED_CAST")
        fun of(
            shape: LiveShape<*>,
            value: Live,
        ): LiveSubject = LiveSubject(shape, (shape as LiveShape<Live>).key(value))
    }
}

/** The key a candidate of an entry type stands for, so a handler runs for the entry the value names and no other. */
internal fun LiveShape<*>.entryKey(candidate: Param.Candidate): String? =
    inputs
        .firstOrNull { input ->
            input.type.entryClass
                ?.java
                ?.isAssignableFrom(candidate.entry.java) == true
        }?.name

/** The entry class of a `ResourceIdentity<E>` key, or null for any other key. */
@Suppress("UNCHECKED_CAST")
private val KType.entryClass: KClass<out Entry>?
    get() {
        if (classifier != ResourceIdentity::class) return null
        return (arguments.single().type?.classifier as? KClass<*>)?.takeIf {
            Entry::class.java.isAssignableFrom(
                it.java,
            )
        } as KClass<out Entry>?
    }

private fun RuleInput.accepts(identity: Identity): Boolean = (type.classifier as KClass<*>).isInstance(identity)
