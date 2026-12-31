package com.typewritermc.engine.live

import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.TypedPath
import com.typewritermc.authoring.bind
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.EventBindings
import com.typewritermc.engine.events.couldRun
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.Arrival
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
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
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.transition
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/**
 * Tells handlers on `Added`, `Changed` and `Removed` of live values what changed, at most once per tick and value.
 *
 * It watches the values some handler could run for, of whoever is here, of this engine and of published entries, and
 * compares each settled answer with the one before. Who else reads a value never matters here, so a new reader cannot
 * look like a change. A value that starts or stops being watched, by a join, a quit or a publication, is told with
 * [Because.Tracking]; one still loading keeps its last answer. What is shown ends once [shownOn] lets it go. [fire] gets
 * each event with the entry its value belongs to, if it names one.
 */
internal class LiveEvents(
    private val graph: EngineGraph,
    private val watched: List<LivePlan>,
    bindings: EventBindings,
    eventShapes: EventShapes,
    private val shownOn: ShownOn,
    private val fire: (event: Event, about: ResourceId?) -> Unit,
) : AutoCloseable {
    private val query = WatchedValues(Handlers(watched, bindings, eventShapes))
    private val observing = if (watched.isEmpty()) null else graph.observe(query)

    private var answers: Map<Identity, Map<LiveKey<*>, Followed>> = emptyMap()

    /** The last answer told of each value, and when everyone it names had come. */
    private val seen = HashMap<LiveKey<*>, Told>()

    /** Tells what changed since the last call. Only the worker that works out live values calls it. */
    fun settle() {
        if (observing == null) return
        val before = answers
        val now = graph.read(query)
        if (now !== before) tell(before, now)
        shownOn.keys.forEach { key -> now[key.owner]?.get(key)?.let { follow(key, it) } }
    }

    private fun tell(
        before: Map<Identity, Map<LiveKey<*>, Followed>>,
        now: Map<Identity, Map<LiveKey<*>, Followed>>,
    ) {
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
        watched: Followed,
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
        if (shownOn.shows(key, previous, answer)) return
        if (answer == LiveAnswer.Absent(Because.Tracking)) seen -= key else seen[key] = told
        val because = ((answer as? LiveAnswer.Absent) ?: (previous as? LiveAnswer.Absent))?.because ?: Because.Value
        StoredSubscription(key.declaration)
            .transition(key.owner, (previous as? LiveAnswer.Present)?.value, (answer as? LiveAnswer.Present)?.value, because)
            ?.let { fire(it, key.about) }
    }

    override fun close() {
        observing?.close()
        shownOn.close()
    }
}

/** The entry a value belongs to, when it names one, such as an audience somebody is in. */
private val LiveKey<*>.about: ResourceId?
    get() =
        identities.values
            .filterIsInstance<ResourceIdentity<*>>()
            .singleOrNull()
            ?.resource

/** What a watched value is now, and when everyone it names came. */
private data class Followed(
    val answer: RuleAnswer<LiveAnswer<Live>>,
    val arrivals: List<Long?>,
)

private class Told(
    val answer: LiveAnswer<Live>,
    val arrivals: List<Long?>,
)

/** The handlers among these on the lifecycle of one of the live types [shapes] describe. */
internal fun List<HandlerPlan<*>>.live(shapes: List<LiveShape<*>>): List<LivePlan> =
    mapNotNull { plan ->
        val declaration = plan.liveSubscription ?: return@mapNotNull null
        shapes.firstOrNull { it.declaration == declaration }?.let { shape -> LivePlan(plan, shape) }
    }

/** A handler on the lifecycle of the live type [shape] describes. */
internal data class LivePlan(
    val plan: HandlerPlan<*>,
    val shape: LiveShape<*>,
) {
    /** The key that says whose value it is: the first that is an identity. */
    val owner: RuleInput = shape.inputs.first { Identity::class.java.isAssignableFrom((it.type.classifier as KClass<*>).java) }

    /** The kind of entry the handler needs for the key [input], or null when it hears of any the key allows. */
    fun entryAt(input: RuleInput): KClass<out Entry>? =
        plan.params
            .filterIsInstance<Param.Candidate>()
            .firstOrNull { !it.optional && shape.inputs.entryKey(it) == input.name }
            ?.entry
}

/** The declaration a handler on a value's lifecycle subscribes to, or null for any other handler. */
private val HandlerPlan<*>.liveSubscription: String?
    get() = ((subscription as? HandlerSubscription.Object)?.instance as? StoredSubscription)?.declaration

/** The handlers that hear of live values, which never change while an engine runs. */
private class Handlers(
    val plans: List<LivePlan>,
    val bindings: EventBindings,
    val shapes: EventShapes,
)

/** The answers of every watched value by the subject it is watched for. An unchanged subject keeps its map. */
private data class WatchedValues(
    val handlers: Handlers,
) : Query<EngineState, Map<Identity, Map<LiveKey<*>, Followed>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Identity, Map<LiveKey<*>, Followed>> =
        reads.read(Owners(handlers)).mapValues { (subject, plans) -> reads.read(WatchedOf(subject, plans, handlers)) }
}

/** Who and what can own a value that one of [handlers] hears of, each with the handlers on such a value. */
private data class Owners(
    val handlers: Handlers,
) : Query<EngineState, Map<Identity, List<LivePlan>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Identity, List<LivePlan>> {
        val owners = LinkedHashMap<Identity, MutableList<LivePlan>>()
        for (plan in handlers.plans) {
            plan.owner
                .candidates { entry -> reads.read(EntriesOf(plan.entryAt(plan.owner) ?: entry, null)).map { it.id } }
                .forEach { owners.getOrPut(it) { mutableListOf() } += plan }
        }
        return owners
    }
}

/** The answers of the values of [subject] that some of [plans] hears of. */
private data class WatchedOf(
    val subject: Identity,
    val plans: List<LivePlan>,
    val handlers: Handlers,
) : Query<EngineState, Map<LiveKey<*>, Followed>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<LiveKey<*>, Followed> {
        val entry = (subject as? ResourceIdentity<*>)?.let { reads.read(AppliedContent).entry(it) }
        return plans
            .filter { live ->
                val plan = live.plan
                val subscription = plan.liveSubscription?.let(::StoredSubscription)
                plan.couldRun(plan.event, subject, handlers.shapes[plan.event], handlers.bindings, subscription) { candidate ->
                    entry?.takeIf { live.shape.inputs.entryKey(candidate) == live.owner.name }
                }
            }.flatMapTo(linkedSetOf()) { it.keys(subject) }
            .associateWith { key ->
                Followed(
                    answerOf {
                        reads.read(LiveHere(key)) ?: LiveAnswer.Absent(Because.Tracking)
                    },
                    key.identities.values.map { reads.read(Arrival(it)) },
                )
            }
    }

    /** The values of [subject] this handler could run for: every combination of its other keys. */
    context(reads: QueryReads<EngineState>)
    private fun LivePlan.keys(subject: Identity): List<LiveKey<Live>> =
        shape.keysOf { input ->
            when {
                input == owner -> listOf(subject)
                input.type.classifier == BoundPath::class -> formulas(subject)
                else -> others(input, subject)
            }
        }

    /** The formulas about [subject] of the entries this handler takes, each at its place in its entry. */
    context(reads: QueryReads<EngineState>)
    private fun LivePlan.formulas(subject: Identity): List<BoundPath<*>> {
        val candidate = plan.params.filterIsInstance<Param.Candidate>().single { it.watches != null }
        return entriesFor(candidate.entry, subject)
            .map { checkNotNull(candidate.watches).bind(it) }
            .filter { it.watchedFor(subject) }
    }

    context(reads: QueryReads<EngineState>)
    private fun LivePlan.others(
        input: RuleInput,
        subject: Identity,
    ): List<Identity> = input.candidates { entry -> entriesFor(entryAt(input) ?: entry, subject) }

    context(reads: QueryReads<EngineState>)
    private fun entriesFor(
        entry: KClass<out Entry>,
        subject: Identity,
    ): List<ResourceIdentity<*>> =
        reads
            .read(EntriesOf(entry, null))
            .map { it.id }
            .filter { id -> (answerOf { reads.read(AppliesTo(id, subject)) } as? RuleAnswer.Ready)?.value != false }
}

/** What the value that a lifecycle event is about is called by: its keys, which the [inputs] of its type name. */
internal class ValueKeys(
    private val inputs: List<RuleInput>,
    private val keys: Map<String, Any>,
) {
    /** Whether [id] is the entry this value names, or the value names no entry [param] could be. */
    fun names(
        id: ResourceIdentity<*>,
        param: Param.Candidate,
    ): Boolean {
        param.watches?.let { return it.bind(id) in keys.values }
        val name = inputs.entryKey(param) ?: return true
        return keys[name] == id
    }

    companion object {
        @Suppress("UNCHECKED_CAST")
        fun of(
            shape: LiveShape<*>,
            value: Live,
        ) = ValueKeys(shape.inputs, (shape as LiveShape<Live>).key(value).keys)

        @Suppress("UNCHECKED_CAST")
        fun of(
            shape: StoredShape<*>,
            value: Stored,
        ) = ValueKeys(
            shape.inputs,
            buildMap { (shape as StoredShape<Stored>).keys(value).forEach { (name, key) -> if (key is Owner) put(name, key.held) } },
        )
    }
}

/** This field in the copy [entry] is of its resource. */
private fun TypedPath<*, *>.bind(entry: ResourceIdentity<*>): BoundPath<*> = bind(entry.resource, entry.path.segments)

/** The key a candidate of an entry type stands for, so a handler runs for the entry the value names and no other. */
internal fun List<RuleInput>.entryKey(candidate: Param.Candidate): String? =
    this
        .firstOrNull { input ->
            input.type.entryClass
                ?.java
                ?.isAssignableFrom(candidate.entry.java) == true
        }?.name
