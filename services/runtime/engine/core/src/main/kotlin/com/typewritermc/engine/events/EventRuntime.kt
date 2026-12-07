package com.typewritermc.engine.events

import com.typewritermc.engine.session.PresenceFollow
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.HeldBookConditions
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Emitter
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveResolver
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.VerdictHandler
import com.typewritermc.events.pass
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.reflect.KClass
import kotlin.time.Duration

/** The engine parts the event runtime is built from, as the engine's Koin finds them. */
class EventParts(
    val handlers: List<HandlerPlan<*>>,
    val shapes: List<EventShape<*>>,
    val sources: List<Source<*, *>>,
    val live: List<LiveResolver<*>>,
)

/**
 * Runs handlers for every occurrence on one engine. A source's occurrence is decided inline: each verdict handler runs
 * once per combination of its resolved parameters, the verdicts merge into one outcome, and the source applies it
 * before [Sink.decide] returns. Its follow ups and after handlers run as one chain of its subject on [chains]; an event
 * they emit through [Emitter] is decided and handled in a chain of its own, and a start fired into an entry merges with
 * an equal start still parked.
 *
 * An occurrence about a subject this engine does not hold ([holding]), from a source or emitted, runs no handler here
 * and is dropped until cross engine delivery forwards it; [DroppedEvents] logs and counts each on the runtime's telemetry. Occurrences without a
 * subject, or about an engine, always run.
 *
 * Each source is served the keys some handler could run for ([Source]): a subject this engine holds whose kind the
 * event is about, or none for an event without a subject, with each subscription a runnable handler uses (every
 * published entry of an entry subscription type). The keys are the source's demand in the engine graph: they are
 * found at once and again on each [publish] and each change of what this engine holds, a key opens as soon as it is
 * found, and a key no longer found closes only once it stayed unfound for the [grace], so a player who leaves and
 * returns within it costs the source nothing. A source opens before its first key, is told each net change, and
 * closes once no key is left.
 *
 * An event without a subject, such as a tick, turns a handler's required identity parameter that no event field fills
 * into a query: the handler runs once for every subject of that kind this engine holds, each as the run's subject; a
 * handler that asks for no player runs once.
 */
class EventRuntime(
    private val parts: EventParts,
    private val chains: Chains,
    private val holding: Holding,
    openTelemetry: OpenTelemetry,
    scope: CoroutineScope,
    grace: DemandGrace,
) : OpenSources,
    AutoCloseable {
    private val costs = HandlerCosts(openTelemetry)
    private val dropped = DroppedEvents(openTelemetry)
    private val shapes = parts.shapes.associateBy { it.event }
    private val verdicts = parts.handlers.filterIsInstance<VerdictHandler<*>>()
    private val afters = parts.handlers.filterIsInstance<AfterHandler<*>>()
    private val served = LinkedHashMap<Source<*, *>, Served>()
    private val openNow = MutableStateFlow<List<OpenSource>>(emptyList())

    override val open: StateFlow<List<OpenSource>> = openNow.asStateFlow()

    override val closeWithin: Duration = grace.grace + grace.grace

    /** The engine graph this runtime reads entries, values and its sources' keys from. */
    val graph = EngineGraph(holding.engine, holding.claims, grace.grace, DemandListener(::demandChanged), grace.time)
    private val content: EngineContent get() = graph.state.content
    private val presence = PresenceFollow()
    private val sessions =
        SessionEvents(
            graph,
            joins = parts.handlers.any { it.takes(ProtagonistJoined::class) },
            leaves = parts.handlers.any { it.takes(ProtagonistLeft::class) },
            fire = { startHere(it) },
        )

    /** Each source's keys, observed so the keys it reads stay demanded. */
    private val keys =
        parts.sources.map { source ->
            ServedKeys(source, parts.handlers.filter { it.serves(source) }, shapes[source.event]?.subjectType)
        }
    private val observers = keys.map(graph::observe) + graph.observe(HeldBookConditions)

    // A claim reaches the graph on the thread that made it, so the source events of the same platform event decide.
    private val following: AutoCloseable = holding.observeClaims { change(::holdClaims) }
    private val reading: Job =
        scope.launch {
            holding.follow(presence.followed).collect { followed ->
                change {
                    val rows = presence.apply(followed, graph.state.followed)
                    if (rows.isNotEmpty()) {
                        graph.follow(rows)
                        sessions.followed()
                    }
                }
            }
        }

    init {
        // The sessions claimed before the runtime started arrive with it, as a reloaded engine takes its sessions over.
        change { sessions.claimed(emptyMap(), graph.state.claims) }
        // A claim changed between the graph's start and the observing above arrives now.
        change(::holdClaims)
    }

    /** Brings the graph to the claims the engine holds now; an unchanged set starts no revision. */
    private fun holdClaims() {
        val claims = holding.claims
        val before = graph.state.claims
        if (claims != before) {
            graph.hold(claims)
            sessions.claimed(before, claims)
        }
    }

    private val expiring: Job =
        scope.launch {
            while (true) {
                // An idle timer: waiting out the grace does no work, so it holds no tick.
                @Suppress("ForbiddenMethodCall/engineWaits")
                delay(grace.grace)
                expire()
            }
        }

    /**
     * Makes [published] the content every following occurrence sees, in one advance of the engine graph, and finds each
     * source's keys again.
     */
    fun publish(published: EngineContent) = change { graph.publish(published) }

    @Synchronized
    private fun change(advance: () -> Unit) {
        advance()
        keys.forEach(graph::read)
        graph.read(HeldBookConditions)
    }

    /**
     * Ends the grace of every key no longer demanded since longer than the grace: its source is told it closed. The
     * runtime calls it on its own once per grace.
     */
    @Synchronized
    fun expire() = graph.expire()

    /**
     * Tells each source the keys that opened and closed in the graph, opening and closing sources to match, and follows
     * the sessions of each protagonist the graph demands.
     */
    private fun demandChanged(
        opened: Set<InputKey<*, *>>,
        closed: Set<InputKey<*, *>>,
    ) {
        presence.open(opened.filterIsInstance<FollowedSessions>().mapTo(linkedSetOf()) { it.protagonist }, graph.revision)
        val gone = closed.filterIsInstance<FollowedSessions>().mapTo(linkedSetOf()) { it.protagonist }
        if (gone.isNotEmpty()) graph.follow(presence.close(gone))
        val sources = (opened + closed).filterIsInstance<Serves>().mapTo(linkedSetOf()) { it.source }
        sources.forEach { source ->
            val gained = opened.filterIsInstance<Serves>().filter { it.source == source }.mapTo(linkedSetOf()) { it.key }
            val lost = closed.filterIsInstance<Serves>().filter { it.source == source }.mapTo(linkedSetOf()) { it.key }
            val open = served[source] ?: source.serveWith().also { served[source] = it }
            open.change(gained, lost)
            if (open.keys.isEmpty()) served.remove(source)?.serving?.close()
        }
        if (sources.isNotEmpty()) openNow.value = openSources()
    }

    @Synchronized
    override fun close() {
        following.close()
        reading.cancel()
        expiring.cancel()
        sessions.close()
        observers.forEach(AutoCloseable::close)
        served.values.forEach { it.serving.close() }
        served.clear()
        openNow.value = emptyList()
    }

    private fun openSources(): List<OpenSource> =
        served.map { (source, open) -> OpenSource(source::class.java.name, source.event.java.name, open.keys.toList()) }

    /** An open source and the keys it serves. */
    private class Served(
        val serving: Serving<Any>,
    ) {
        val keys = linkedSetOf<EventKey<Any>>()

        fun change(
            opened: Set<EventKey<Any>>,
            closed: Set<EventKey<Any>>,
        ) {
            keys += opened
            keys -= closed
            if (opened.isNotEmpty() || closed.isNotEmpty()) serving.changed(opened, closed)
        }
    }

    private fun <E : Event, S : Any> Source<E, S>.serveWith(): Served {
        @Suppress("UNCHECKED_CAST")
        return Served(open(sink()) as Serving<Any>)
    }

    /** Whether this handler takes occurrences of [event]. */
    private fun HandlerPlan<*>.takes(event: KClass<out Event>): Boolean = this.event.java.isAssignableFrom(event.java)

    /** Whether this handler takes [source]'s events with the subscription class [source] carries. */
    private fun HandlerPlan<*>.serves(source: Source<*, *>): Boolean {
        if (!event.java.isAssignableFrom(source.event.java)) return false
        val type = subscription?.type ?: Unit::class
        return source.subscription.java.isAssignableFrom(type.java)
    }

    /**
     * Queues [event] as a chain: it is decided on the chain's worker, then its follow ups and after handlers run there.
     * An event about a subject this engine does not hold is dropped.
     */
    fun emit(event: Event) = start(event, repeat = 0)

    /**
     * Queues [event] as a chain on this engine whatever it holds: a session event runs where its lease fact was seen, so
     * a protagonist's leave runs on the engine that held it last, which no longer holds it.
     */
    private fun startHere(event: Event) =
        chains.start(subjectOf(event), nameOf(event)) {
            val published = content
            after(event, null, decideOn(event, null, published), published)
        }

    /**
     * Queues [event] as [emit] does. A start fired into an entry merges into an equal start still parked, except that
     * [repeat], the count of earlier equal starts in the same fire, keeps each repeat a run of its own.
     */
    internal fun start(
        event: Event,
        repeat: Int,
    ) {
        val subject = subjectOf(event)
        if (subject != null && !holding.holds(subject)) {
            dropped.unheld(event, subject)
            return
        }
        val key =
            when {
                event !is TriggeredEvent<*> -> null
                repeat == 0 -> event
                else -> event to repeat
            }
        chains.start(subject, nameOf(event), key) {
            val published = content
            after(event, null, decideOn(event, null, published), published)
        }
    }

    private fun <E : Event> sink(): Sink<E> =
        object : Sink<E> {
            override fun decide(
                event: E,
                origin: Origin?,
                apply: (Outcome<E>) -> Unit,
            ) {
                val subject = subjectOf(event)
                if (subject != null && !holding.holds(subject)) {
                    dropped.unheld(event, subject)
                    return
                }
                val published = content
                val decision = decideOn(event, origin, published)
                apply(decision.outcome)
                if (decision.followUps.isEmpty() && afters.none { it.accepts(decision.outcome.event) }) return
                chains.start(subject, nameOf(event)) { after(event, origin, decision, published) }
            }
        }

    private fun <E : Event> decideOn(
        event: E,
        origin: Origin?,
        published: EngineContent,
    ): Decision<E> {
        val ranked =
            verdicts.filter { it.accepts(event) }.flatMap { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as VerdictHandler<Event>
                runs(plan, event, origin, null, published).map { run ->
                    val verdict =
                        measured(event) {
                            try {
                                plan.run(event, run.values)
                            } catch (
                                @Suppress("TooGenericExceptionCaught") failure: Exception,
                            ) {
                                log.log(Level.WARNING, "A verdict handler failed and counts as a pass.", failure)
                                pass()
                            }
                        }
                    Ranked(verdict, run.priority)
                }
            }
        return merge(event, ranked)
    }

    private suspend fun <E : Event> after(
        source: E,
        origin: Origin?,
        decision: Decision<E>,
        published: EngineContent,
    ) = withContext(ChainEmitter(published)) {
        decision.followUps.forEach { it() }
        val event = decision.outcome.event
        afters
            .filter { it.accepts(event) && (decision.outcome is Outcome.Allowed || Param.Outcome in it.params) }
            .forEach { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as AfterHandler<Event>
                runs(plan, event, origin, decision.outcome, published).forEach { run ->
                    measured(event) {
                        try {
                            plan.run(event, run.values)
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (
                            @Suppress("TooGenericExceptionCaught") failure: Exception,
                        ) {
                            log.log(Level.WARNING, "An after handler on ${source::class.simpleName} failed.", failure)
                        }
                    }
                }
            }
    }

    /**
     * Where the handlers of one chain emit: each event starts a chain of its own, and links resolve against [published],
     * the publication the chain started with.
     */
    internal inner class ChainEmitter(
        val published: EngineContent,
    ) : Emitter {
        override fun emit(event: Event) = start(event, repeat = 0)

        /**
         * Starts each entry of [targets] that [published] holds and that applies to [subject], with [context]; a target
         * listed several times starts that many times.
         */
        fun fire(
            targets: List<ResourceId>,
            context: Context,
            subject: Identity,
        ) {
            val repeats = HashMap<ResourceId, Int>()
            targets
                .mapNotNull(published::entry)
                .filter { graph.read(AppliesTo(it.id, subject)) }
                .forEach { linked ->
                    val repeat = repeats.getOrDefault(linked.id, 0)
                    repeats[linked.id] = repeat + 1
                    this@EventRuntime.start(TriggeredEvent(linked.id, linked.entry, subject, context), repeat)
                }
        }
    }

    /** Runs [block] and records its time as one handler run on [event]. */
    private inline fun <T> measured(
        event: Event,
        block: () -> T,
    ): T {
        val started = System.nanoTime()
        try {
            return block()
        } finally {
            costs.record(event::class, System.nanoTime() - started)
        }
    }

    private class Run(
        val values: List<Any?>,
        val priority: Int,
    )

    /**
     * Every run of [plan] for [event]: one per subject (the event's own, or each queried identity for an event without
     * one), and per subject one per combination of resolved parameters.
     */
    private fun runs(
        plan: HandlerPlan<*>,
        event: Event,
        origin: Origin?,
        outcome: Outcome<*>?,
        published: EngineContent,
    ): List<Run> {
        val subjects = subjectOf(event)?.let(::listOf) ?: queried(plan, event) ?: listOf(null)
        return subjects.flatMap { runs(plan, event, it, origin, outcome, published) }
    }

    /**
     * The identities a handler on an event without a subject runs for: the subjects this engine holds (the held set the
     * sources and book conditions read) of its first required identity parameter that no event field fills; null when it
     * asks for none, so it runs once. A live trait it also asks for narrows each run to a subject live on this host.
     */
    private fun queried(
        plan: HandlerPlan<*>,
        event: Event,
    ): List<Identity>? {
        val fields = identitiesOf(event)
        val param =
            plan.params.filterIsInstance<Param.Identity>().firstOrNull { param ->
                !param.optional && fields.none { param.type.isInstance(it) }
            } ?: return null
        return graph.read(HeldSubjects).filter { param.type.isInstance(it) }
    }

    /** The published entries [param] offers for [subject]: of the event's class or subscription when it asks for one. */
    private fun candidates(
        param: Param.Candidate,
        event: Event,
        subject: Identity?,
        context: Context,
        published: EngineContent,
    ): List<Candidate<*>> {
        val about = if (param.ofEvent) event::class else null
        val subscription = if (param.ofSubscription) (event as? SubscribedEvent<*>)?.subscription else null
        return published
            .entries(param.entry, about)
            .filter { (!param.ofSubscription || it.entry == subscription) && graph.read(AppliesTo(it.id, subject)) }
            .map { Candidate(it.id, it.entry, it.priority, subject, context, graph.reader) }
    }

    /** Every combination of resolved parameters for [subject]: one run per candidate, none when a required one is missing. */
    private fun runs(
        plan: HandlerPlan<*>,
        event: Event,
        subject: Identity?,
        origin: Origin?,
        outcome: Outcome<*>?,
        published: EngineContent,
    ): List<Run> {
        val context = if (event is TriggeredEvent<*>) event.context else Context.EMPTY.with(event)
        val options =
            plan.params.map { param ->
                when (param) {
                    is Param.Candidate -> {
                        val found = candidates(param, event, subject, context, published)
                        if (found.isEmpty() && param.optional) listOf(null) else found
                    }

                    else -> {
                        val value = resolve(param, event, subject, origin, outcome, published)
                        if (value == null && !param.optional) emptyList() else listOf(value)
                    }
                }
            }
        val combinations = options.fold(listOf(emptyList<Any?>())) { acc, values -> acc.flatMap { prefix -> values.map { prefix + it } } }
        return combinations.map { values ->
            Run(values, values.filterIsInstance<Candidate<*>>().maxOfOrNull { it.priority } ?: EXTENSION_PRIORITY)
        }
    }

    private fun resolve(
        param: Param,
        event: Event,
        subject: Identity?,
        origin: Origin?,
        outcome: Outcome<*>?,
        published: EngineContent,
    ): Any? =
        when (param) {
            is Param.Identity -> {
                subject?.takeIf { param.type.isInstance(it) }
                    ?: identitiesOf(event).firstOrNull { param.type.isInstance(it) }
            }

            is Param.Trait -> {
                subject?.let { liveOf(it) }?.takeIf { param.type.isInstance(it) }
            }

            is Param.Triggered -> {
                // The entry as the publication applied now holds it: a start whose entry it no longer holds runs no
                // handler, never one against the publication it fired in.
                (event as? TriggeredEvent<*>)?.let { fired ->
                    published.entry(fired.resource)?.let { now -> Triggered(fired.copy(entry = now.entry), graph.reader) }
                }
            }

            is Param.Origin -> {
                origin
            }

            is Param.Outcome -> {
                outcome
            }

            is Param.Subscription -> {
                (event as? SubscribedEvent<*>)?.subscription?.takeIf { param.type.isInstance(it) }
            }

            is Param.Candidate -> {
                error("Candidates resolve as runs.")
            }
        }

    private fun HandlerPlan<*>.accepts(event: Event): Boolean {
        if (!this.event.isInstance(event)) return false
        val subscription = subscription
        if (subscription != null && !subscription.type.isInstance((event as? SubscribedEvent<*>)?.subscription)) return false
        val entry = entry ?: return true
        return event is TriggeredEvent<*> && entry.isInstance(event.entry)
    }

    @Suppress("UNCHECKED_CAST")
    private fun subjectOf(event: Event): Identity? =
        when (event) {
            is TriggeredEvent<*> -> event.subject
            else -> (shapes[event::class] as EventShape<Event>?)?.subject(event)
        }

    @Suppress("UNCHECKED_CAST")
    private fun identitiesOf(event: Event): List<Identity> = (shapes[event::class] as EventShape<Event>?)?.identities(event).orEmpty()

    @Suppress("UNCHECKED_CAST")
    private fun liveOf(identity: Identity): Any? =
        parts.live.firstOrNull { it.identity.isInstance(identity) }?.let { (it as LiveResolver<Identity>).live(identity) }

    private fun nameOf(event: Event): String =
        when (event) {
            is TriggeredEvent<*> -> event.entry.name
            else -> event::class.simpleName ?: "event"
        }

    private companion object {
        /** The priority of a handler's verdict when no entry gave it: below every page. */
        const val EXTENSION_PRIORITY = Int.MIN_VALUE

        val log: Logger = Logger.getLogger(EventRuntime::class.java.name)
    }
}
