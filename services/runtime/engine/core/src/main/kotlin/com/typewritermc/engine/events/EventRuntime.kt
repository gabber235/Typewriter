package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.delivery.Delivery
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.EventTarget
import com.typewritermc.engine.delivery.failed
import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.live.EngineLiveReads
import com.typewritermc.engine.live.EventAbout
import com.typewritermc.engine.live.LiveDerive
import com.typewritermc.engine.live.LiveEvents
import com.typewritermc.engine.live.LiveProducers
import com.typewritermc.engine.live.LiveSample
import com.typewritermc.engine.live.LiveSubject
import com.typewritermc.engine.live.LiveWriters
import com.typewritermc.engine.live.Producer
import com.typewritermc.engine.live.Rechecks
import com.typewritermc.engine.live.WatchedFormulas
import com.typewritermc.engine.observation.EngineObservation
import com.typewritermc.engine.observation.ObservationTarget
import com.typewritermc.engine.observation.OwnAnswers
import com.typewritermc.engine.session.PresenceFollow
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.sources
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.GraphReader
import com.typewritermc.engine.values.HeldBookConditions
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.PublicationPin
import com.typewritermc.engine.values.StoredRows
import com.typewritermc.engine.values.requireConfigurations
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Delivered
import com.typewritermc.events.Emitter
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventReason
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HasChat
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.RealmSettings
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.StoredHandler
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.VerdictHandler
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.RunRefused
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.liveRuleProviders
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.storedRuleProviders
import com.typewritermc.types.ResourceId
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.reflect.typeOf
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** The engine parts the event runtime is built from, as the engine's Koin finds them. */
class EventParts(
    val handlers: List<HandlerPlan<*>>,
    val shapes: List<EventShape<*>>,
    val sources: List<Source<*, *>>,
    val providers: List<RuleProvider>,
    val values: ValueParts = ValueParts(),
)

/** The stored and live types an engine knows, the live ones it works out itself, and the rules that derive one from others. */
class ValueParts(
    val stored: List<StoredShape<*>> = emptyList(),
    live: List<LiveShape<*>> = emptyList(),
    val computed: List<ComputedLive<*>> = emptyList(),
    val derived: List<MaintainedRule<*, *>> = emptyList(),
) {
    /** Every source part that names a generic live type brings its shape, and they are all the same. */
    val live: List<LiveShape<*>> = live.distinctBy { it.declaration }
}

/**
 * Runs handlers for every occurrence on one engine. A source's occurrence is decided inline: each verdict handler runs
 * once per combination of its resolved parameters, the verdicts merge into one outcome, and the source applies it
 * before [Sink.decide] returns. Its follow ups and after handlers run as one chain of its subject on [chains]; an event
 * they emit through [Emitter] is decided and handled in a chain of its own, and a start fired into an entry merges with
 * an equal start still parked.
 *
 * A shared event of a source here also goes to each engine that observes it, once it was allowed and applied, and a rule
 * on a shared event this engine has no source of runs on what the engine with one sends ([EngineObservation]).
 *
 * An occurrence about a subject this engine does not hold ([holding]) runs no handler here. An emitted event runs once on
 * every engine that holds its subject ([EngineDelivery]), on this one without waiting for the others. It is for the
 * connections held when it was emitted: one that quit, moved or connected again before its chain starts drops it, and
 * so does everything a running chain starts about its own subject after that. A source's
 * occurrence, a start of an entry, and an event nobody holds the subject of are dropped, and [DroppedEvents] logs and
 * counts each on the runtime's telemetry. Occurrences without a subject always run. A core session event runs where its lease
 * fact was seen whatever this engine holds, so a protagonist's leave runs on the engine it left, and what its chain
 * starts about the same subject runs there too.
 *
 * Each source is served the keys some handler could run for ([Source]): a subject this engine holds whose kind the
 * event is about, or none for an event without a subject, with each subscription a runnable handler uses (every
 * published entry of an entry subscription type). The keys are the source's demand in the engine graph: they are
 * found at once and again on each [publish] and each change of what this engine holds, a key opens as soon as it is
 * found, and a key no longer found closes only once it stayed unfound for the [grace], so a player who leaves and
 * returns within it costs the source nothing. A source opens before its first key, is told each net change, and
 * closes once no key is left.
 *
 * An entry runs as a candidate, and a link starts it, only for a subject its book applies to ([AppliesTo]): a book's
 * condition is read through the engine graph and kept for every held protagonist ([HeldBookConditions]).
 *
 * An event without a subject, such as a tick, turns a handler's required identity parameter that no event field fills
 * into a query: the handler runs once for every subject of that kind this engine holds, each as the run's subject; a
 * handler that asks for no player runs once.
 * The composition root passes the host services explicitly so each runtime owns its observers.
 */
@Suppress("LongParameterList")
class EventRuntime(
    private val parts: EventParts,
    private val chains: Chains,
    private val holding: Holding,
    openTelemetry: OpenTelemetry,
    private val scope: CoroutineScope,
    grace: DemandGrace,
    private val ticks: TickEnds? = null,
    private val stored: EngineStoredData? = null,
    answerWithin: Duration = 5.milliseconds,
    private val delivery: EngineDelivery? = null,
    private val observation: EngineObservation? = null,
) : AutoCloseable {
    private val window = VerdictWindow(ticks, answerWithin)
    private val dropped = DroppedEvents(openTelemetry)
    private val shapes = parts.shapes.associateBy { it.event }
    private val verdicts = parts.handlers.filterIsInstance<VerdictHandler<*>>()
    private val afters = parts.handlers.filterIsInstance<AfterHandler<*>>()
    private val served = LinkedHashMap<Source<*, *>, Served>()
    private val providers =
        parts.providers + storedRuleProviders(parts.values.stored) + liveRuleProviders(parts.values.live) + realmSettings(::engineGraph)
    private val bindings = EventBindings(providers)

    /** Every source this engine has, for handlers and live writers alike. */
    private val sources = parts.sources + stored?.sources(scope, parts.values.stored).orEmpty()
    private val producers =
        LiveProducers(
            liveProducers(),
            parts.values.computed,
            parts.values.derived.map { LiveDerive(it, parts.values.live) } + WatchedFormulas.of(parts.values.live),
            parts.values.live,
        )

    /** Each source's keys, observed so the keys it reads stay demanded. */
    private val keys =
        sources.map { source ->
            ServedKeys(source, parts.handlers.filter { it.serves(source) }, shapes[source.event], bindings)
        }

    /**
     * The engine graph this runtime reads entries, values, presence and its sources' keys from. It starts with no
     * claims: the first hold brings them, so each session arrives once.
     */
    val graph =
        EngineGraph(
            holding.engine,
            emptyMap(),
            grace,
            DemandListener(::demandChanged),
            producers,
            observation?.initial(keys),
        )
    private val writers = LiveWriters(graph, producers) { EventAbout(subjectOf(it), identitiesOf(it)) }
    private val rechecks = Rechecks(graph)
    private val content: EngineContent get() = graph.state.content
    private val presence = PresenceFollow()
    private val sessions = SessionEvents(graph, parts.handlers, bindings, shapes, ::wants, fire = ::startHere)

    private val liveEvents = LiveEvents(graph, afters + verdicts, parts.values.live, bindings, shapes, fire = ::tellNow)

    /** What the rules here want of the sources of other engines. */
    private val ruleWants =
        RuleWants(
            // A lifecycle rule runs where its value lives, and a subscribed event belongs to the engine that subscribed.
            afters.filter { it !is StoredHandler<*> && it.subscription == null },
            parts.shapes.map { it.event }.filter { observation?.wants(it) == true },
            shapes,
            bindings,
        )
    private val observers =
        keys.map(graph::observe) + graph.observe(HeldBookConditions) +
            listOfNotNull(observation).flatMap { listOf(graph.observe(ruleWants), graph.observe(OwnAnswers)) }

    init {
        graph.supply = ::sampleHere
        stored?.attach(graph, ::change)
        delivery?.attach(
            graph,
            object : EventTarget {
                override fun subjectOf(event: Event) = this@EventRuntime.subjectOf(event)

                override fun deliver(
                    delivery: Delivery,
                    guard: suspend () -> Delivered.Failed?,
                ) = this@EventRuntime.deliver(delivery, guard)

                override suspend fun idleReason(delivery: Delivery) = this@EventRuntime.idleReason(delivery)
            },
        )
    }

    init {
        observation?.attach(
            graph,
            object : ObservationTarget {
                override fun change(advance: () -> Unit) = this@EventRuntime.change(advance)

                override fun request() = rechecks.request()

                override fun subjectOf(event: Event) = this@EventRuntime.subjectOf(event)

                override fun observed(
                    event: Event,
                    origin: Origin?,
                ) = this@EventRuntime.observed(event, origin)
            },
            producers.declarations,
        )
    }

    // A claim reaches the graph on the thread that made it, so the source events of the same platform event decide with it.
    private val following: AutoCloseable = holding.observeClaims { change(::holdClaims) }

    // The reader half follows what the graph demands of the sessions bucket.
    private val reading: Job =
        holding.follow(presence.followed).let { changes ->
            scope.launch {
                changes.collect { followed ->
                    change { graph.follow(presence.apply(followed, graph.state.followed)) }
                }
            }
        }

    init {
        // Link every deployed occurrence signature before any source can invoke an extension.
        parts.handlers.forEach { plan ->
            parts.shapes.filter { plan.event.java.isAssignableFrom(it.event.java) }.forEach { bindings.availableLayout(plan, it) }
        }
        change(::holdClaims)
    }

    /** Brings the graph to the claims the engine holds now; unchanged claims start no revision. */
    private fun holdClaims() {
        val claims = holding.claims
        val before = graph.state.claims
        if (claims == before) return
        graph.hold(claims)
        sessions.claimed(before, claims)
    }

    // Live values are sampled before the tick's chains start, so a chain sees the tick it follows.
    private val sampling: AutoCloseable = chains.beforeStart(::sampleTick)

    private val providerChanges =
        providers.mapNotNull { provider ->
            provider.state?.let { state ->
                scope.launch { state.collect { change { graph.providersChanged(setOf(provider.id)) } } }
            }
        }

    private val expiring: Job =
        scope.launch {
            while (true) {
                // An idle timer: waiting out the grace does no work.
                @Suppress("ForbiddenMethodCall/engineWaits")
                delay(grace.grace)
                expire()
            }
        }

    private val answering: AutoCloseable

    init {
        val sampled = if (chains.ticked) emptyList() else listOf(::sampleOnWorker)
        answering = graph.answerOn(scope, rechecks::during)
        rechecks.start(scope, sampled + listOf({ demandAnew(graph) }, liveEvents::settle) + listOfNotNull(observation?.let { it::settle }))
    }

    /**
     * Makes [published] the content every following occurrence sees, in one advance of the engine graph, and finds each
     * source's keys again.
     */
    fun publish(published: EngineContent) =
        change {
            graph.state.copy(content = published).requireConfigurations()
            graph.publish(published)
            stored?.publish(published.values)
        }

    private fun change(advance: () -> Unit) {
        synchronized(this) { advance() }
        if (ticks?.owned == true) demandHere() else demandAnew(graph)
        rechecks.request()
    }

    /**
     * As [demandAnew] on the thread that owns the players. A formula that has to run first runs on the worker, and this
     * thread waits for it only as long as a decision may. A slower one opens its source's keys later, not the tick.
     */
    private fun demandHere() {
        try {
            demandAnew(graph.quickly)
        } catch (_: RunRefused) {
            window.occurrence().within { graph.elsewhere { demandAnew(graph) } }
        }
    }

    /** Finds each source's keys, book conditions and followed sessions again. What did not change costs nothing. */
    private fun demandAnew(reads: GraphReader) {
        keys.forEach { reads.read(it) }
        reads.read(HeldBookConditions)
        sessions.settle(reads)
        observation?.rulesWant(reads.read(ruleWants))
    }

    /**
     * Samples what the tick left behind, on the thread that ends it. What follows from it, such as who is in an audience,
     * is worked out by [rechecks]. The chains of this tick read these samples, also while [rechecks] still works on an
     * earlier tick. One that needs an answer not worked out for them yet suspends until it is.
     */
    private fun sampleTick() = sampleWith(rechecks::commit)

    /** An engine without ticks has no tick end to sample at, so the worker does it. */
    private fun sampleOnWorker() = sampleWith(graph::writeLive)

    private fun sampleWith(write: (Map<LiveKey<*>, LiveSample>) -> Unit) {
        // Until everything was worked out for the newest graph, a value an event is about may still become wanted.
        val due = writers.due(keep = graph.revision > rechecks.settled)
        write(due.samples)
        due.cancelled?.let { throw it }
    }

    /** Samples the values a decision waits for when this thread owns the players: its tick cannot end before it decides. */
    private fun sampleHere(): Boolean {
        if (ticks?.owned != true) return false
        val missing = writers.missing()
        graph.writeLive(missing.samples)
        missing.cancelled?.let { throw it }
        return missing.samples.isNotEmpty()
    }

    /** Whether something waits for what [plan] does: always for a handler, and for a live writer while its value is read. */
    private fun wants(plan: HandlerPlan<*>): Boolean = plan !is LiveWriter<*> || writers.wants(plan.declaration)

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
        stored?.demandChanged(opened.filterIsInstance<StoredRows>().toSet(), closed.filterIsInstance<StoredRows>().toSet())
        // The rows of a follow that closes go once the reader half reports it closed, in order with what it reported.
        presence.open(opened.filterIsInstance<FollowedSessions>().mapTo(linkedSetOf()) { it.protagonist })
        presence.close(closed.filterIsInstance<FollowedSessions>().mapTo(linkedSetOf()) { it.protagonist })
        observation?.demandChanged(opened, closed)
        if (writers.demandChanged(opened, closed)) rechecks.request()
        val sources = (opened + closed).filterIsInstance<Serves>().mapTo(linkedSetOf()) { it.source }
        sources.forEach { source ->
            val gained = opened.filterIsInstance<Serves>().filter { it.source == source }.mapTo(linkedSetOf()) { it.key }
            val lost = closed.filterIsInstance<Serves>().filter { it.source == source }.mapTo(linkedSetOf()) { it.key }
            val open = served[source] ?: source.serveWith().also { served[source] = it }
            open.change(gained, lost)
            if (open.keys.isEmpty()) served.remove(source)?.serving?.close()
        }
    }

    @Synchronized
    override fun close() {
        window.close()
        sampling.close()
        rechecks.close()
        answering.close()
        liveEvents.close()
        following.close()
        reading.cancel()
        sessions.close()
        expiring.cancel()
        providerChanges.forEach(Job::cancel)
        observers.forEach(AutoCloseable::close)
        served.values.forEach { it.serving.close() }
        served.clear()
    }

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

    /** Whether this handler takes [source]'s events with the subscription class [source] carries. */
    private fun HandlerPlan<*>.serves(source: Source<*, *>): Boolean = this !is StoredHandler<*> && this !is LiveWriter<*> && takes(source)

    /**
     * Every writer with each source of its event here, or with none for an event the engine or a handler raises. One
     * whose inputs this engine lacks writes nothing on it.
     */
    private fun liveProducers(): List<Producer> =
        parts.handlers.filterIsInstance<LiveWriter<*>>().flatMap { writer ->
            val live = parts.values.live.firstOrNull { it.declaration == writer.declaration } ?: return@flatMap emptyList()
            sources
                .filter { writer.takes(it) }
                .map { it to shapes[it.event] }
                .ifEmpty { shapes.values.filter { writer.event.java.isAssignableFrom(it.event.java) }.map { null to it } }
                .mapNotNull { (source, shape) ->
                    bindings.availableLayout(writer, shape)?.let { Producer(writer, live, source, shape, it) }
                }
        }

    private fun engineGraph(): EngineGraph = graph

    private fun runReads() = RunReads(EngineStoredReads(graph), EngineLiveReads(graph))

    private fun HandlerPlan<*>.takes(source: Source<*, *>): Boolean {
        if (!event.java.isAssignableFrom(source.event.java)) return false
        val type = subscription?.type ?: Unit::class
        return source.subscription.java.isAssignableFrom(type.java)
    }

    /**
     * Runs [event] on every engine that holds its subject: here as a chain, which decides it on the chain's worker and
     * then runs its follow ups and after handlers there.
     */
    fun emit(event: Event) = emit(event, Lineage.NONE)

    private fun emit(
        event: Event,
        lineage: Lineage,
    ) {
        val subject = subjectOf(event)
        val context = Context.EMPTY.with(event)
        val nobodyElse = subject == null || subject == lineage.here || subject == lineage.everywhere || subject == holding.engine
        if (nobodyElse || delivery == null) return start(event, context, repeat = 0, lineage)
        // Whom it runs for here is whom the other engines need not run it for, wherever they are by then.
        val here = holding.select(checkNotNull(subject), lineage.claimsOf(subject)) ?: return dropped.disconnected(event, subject)
        if (here.isNotEmpty()) queue(event, context, repeat = 0, lineage.about(subject, here).copy(everywhere = subject))
        // A session has one holder, so once it is this engine there is no other to tell.
        if (here.isEmpty() || subject !is Session) forward(event, subject, lineage, here.keys)
    }

    /**
     * Queues a session [event] as a chain on this engine whatever it holds: it runs where its lease fact was seen, so a
     * protagonist's leave runs on the engine that held it last, which no longer holds it.
     */
    private fun startHere(event: Event) = emit(event, Lineage(here = subjectOf(event)))

    /** As [startHere], without waiting for a tick: [rechecks] finds a change of a live value after the tick it is about. */
    private fun tellNow(event: Event) = queue(event, Context.EMPTY.with(event), repeat = 0, Lineage(here = subjectOf(event)), now = true)

    /**
     * Queues [event] on this engine only, with the chain's [context] beside it, and drops it when this engine does not
     * hold its subject. A start fired into an entry merges into an equal start with an equal context still parked,
     * except that [repeat], the count of earlier equal starts in the same fire, keeps each repeat a run of its own.
     * [lineage] is what the chain that starts it hands on.
     */
    private fun start(
        event: Event,
        context: Context,
        repeat: Int,
        lineage: Lineage,
    ) {
        val subject = subjectOf(event)
        // What a leave starts about its subject runs whatever this engine holds, and nobody connects as an engine.
        if (subject == null || subject == lineage.here || subject == holding.engine) {
            return queue(event, context, repeat, lineage.about(subject, claims = emptyMap()))
        }
        val within = lineage.claimsOf(subject)
        val held = holding.select(subject, within) ?: return dropped.disconnected(event, subject)
        val claims = within.ifEmpty { held }
        if (claims.isEmpty()) return dropped.unheld(event, subject)
        queue(event, context, repeat, lineage.about(subject, claims))
    }

    /**
     * Sends [event], which runs here for the sessions in [ranFor], to the other holders of [subject], in the order of the
     * calls, and records whoever did not take it.
     */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun forward(
        event: Event,
        subject: Identity,
        lineage: Lineage,
        ranFor: Set<Session>,
    ) {
        val sent = delivery?.forward(event, subject, lineage, ranFor) ?: return
        sent.invokeOnCompletion { failure ->
            when (failure) {
                null -> dropped.forwarded(event, subject, sent.getCompleted(), ranHere = ranFor.isNotEmpty())
                is CancellationException -> Unit
                else -> log.log(Level.WARNING, "${nameOf(event)} could not be sent on.", failure)
            }
        }
    }

    /**
     * Parks [event] as a chain for the connections of [lineage]. When one of them is gone or was replaced by the time the
     * chain starts, the event is dropped: a player who comes back never gets what waited for their old connection.
     */
    private fun queue(
        event: Event,
        context: Context,
        repeat: Int,
        lineage: Lineage,
        now: Boolean = false,
    ) {
        val key = if (event is TriggeredEvent<*>) listOf(event, context, repeat, lineage.publication, lineage.claims) else null
        val subject = subjectOf(event)
        val run: suspend () -> Unit = execute@{
            if (subject != null && !holding.stillHolds(lineage.claims)) return@execute dropped.disconnected(event, subject)
            val handling = handling(event, lineage, context) ?: return@execute dropped.replaced(event)
            val decision = decideOn(event, handling)
            wrote(decision.outcome)
            after(handling, decision, lineage)
        }
        if (now) chains.startNow(subject, nameOf(event), run) else chains.start(subject, nameOf(event), key, run = run)
    }

    /** What the rules run with now for [event], or null when the publication of [lineage] is not the applied one. */
    private fun handling(
        event: Event,
        lineage: Lineage,
        context: Context = Context.EMPTY.with(event),
    ): Handling? {
        val published = content
        val pin = lineage.publication?.let(::PublicationPin)
        if (pin?.holds(published) == false) return null
        return Handling(event, lineage.origin, null, context, published, pin)
    }

    /**
     * Queues [delivery] as a chain whatever this engine holds by then, and tells how it ended. The chain runs unless
     * [guard] gives an outcome as it starts, and for a publication only while that one is applied.
     */
    private fun deliver(
        delivery: Delivery,
        guard: suspend () -> Delivered.Failed?,
    ): Deferred<Delivered> {
        val result = CompletableDeferred<Delivered>()
        val event = delivery.event
        val lineage =
            Lineage(
                origin = delivery.origin,
                publication = delivery.publication,
                everywhere = delivery.subject.takeIf { delivery.everywhere },
                claims = delivery.claims,
            )
        chains.start(delivery.subject, nameOf(event)) {
            try {
                result.complete(guard() ?: run(event, lineage))
            } finally {
                // The chain failed or the engine stops: what ran before that is not known.
                result.complete(Delivered.Unknown)
            }
        }
        return result
    }

    /**
     * Why [delivery] would run no rule now: its publication is not the applied one, or no rule on its event could run for
     * its subject. Whether one could is asked as for a source's keys, which calls no rule.
     */
    private suspend fun idleReason(delivery: Delivery): Delivered.Failed? {
        val event = delivery.event
        val subject = delivery.subject ?: return NO_RULE
        if (delivery.publication?.let(::PublicationPin)?.holds(content) == false) return PUBLICATION_CHANGED
        val plans = (verdicts + afters).filter { it.takes(event) }
        return if (graph.await(CouldRun(plans, event::class, subject, shapes[event::class], bindings))) null else NO_RULE
    }

    private suspend fun run(
        event: Event,
        lineage: Lineage,
    ): Delivered {
        val handling = handling(event, lineage) ?: return PUBLICATION_CHANGED
        val report = Report()
        val decision = decideOn(event, handling, report)
        wrote(decision.outcome)
        after(handling, decision, lineage, report)
        return report.of(decision.outcome, handling.pin?.replaced == true)
    }

    /** What the rules of one delivered occurrence did, for its sender. */
    private class Report {
        /** Whether a rule was started, so it may have had an effect. */
        @Volatile
        var began = false

        /** Whether a rule threw, could not get its inputs, or gave no verdict in time. */
        @Volatile
        var failed = false

        fun of(
            outcome: Outcome<*>,
            replaced: Boolean,
        ): Delivered =
            when {
                outcome is Outcome.Denied -> Delivered.Denied(outcome.reason)
                replaced -> if (began) PUBLICATION_REPLACED else PUBLICATION_CHANGED
                failed -> Delivered.Failed(EventReason("rule_failed", "A rule failed on the event."))
                began -> Delivered.Done
                else -> Delivered.NotHandled
            }
    }

    private fun <E : Event> sink(): Sink<E> =
        object : Sink<E> {
            override fun decide(
                event: E,
                origin: Origin?,
                apply: (Outcome<E>) -> Unit,
            ) {
                if (event is com.typewritermc.stored.Removed<*> && event.because == com.typewritermc.stored.Because.Tracking) {
                    startHere(event)
                    return
                }
                val subject = subjectOf(event)
                val claims = subject?.let { holding.select(it) }.orEmpty()
                if (subject != null && subject != holding.engine && claims.isEmpty()) {
                    dropped.unheld(event, subject)
                    return
                }
                val lineage = Lineage(origin = origin, claims = claims)
                val handling = checkNotNull(handling(event, lineage))
                val decision = decideOn(event, handling)
                apply(decision.outcome)
                wrote(decision.outcome)
                if (subject != null && decision.outcome is Outcome.Allowed) {
                    observation?.raised(decision.outcome.event, subject, claims, origin, graph.quickly)
                }
                if (decision.followUps.isEmpty() && afters.none { it.takes(decision.outcome.event) }) return
                chains.start(subject, nameOf(event)) { after(handling, decision, lineage) }
            }
        }

    /**
     * Runs the after handlers here on [event], which a source of another engine raised and allowed, for the connections
     * of its subject this engine holds. Its live values and its outcome belong to that engine.
     */
    private fun observed(
        event: Event,
        origin: Origin?,
    ) {
        val subject = subjectOf(event) ?: return
        val claims = holding.select(subject).orEmpty()
        if (claims.isEmpty()) return dropped.unheld(event, subject)
        val lineage = Lineage(origin = origin, claims = claims)
        chains.start(subject, nameOf(event)) {
            if (!holding.stillHolds(claims)) return@start dropped.disconnected(event, subject)
            after(checkNotNull(handling(event, lineage)), Decision(Outcome.Allowed(event), emptyList()), lineage)
        }
    }

    /** Marks the live values an allowed event says something about. */
    private fun wrote(outcome: Outcome<*>) {
        if (outcome is Outcome.Allowed && writers.occurred(outcome.event) && !chains.ticked) rechecks.request()
    }

    private fun <E : Event> decideOn(
        event: E,
        handling: Handling,
        report: Report? = null,
    ): Decision<E> {
        val occurrence = window.occurrence()
        val ranked =
            verdicts.filter { it.takes(event) }.flatMap { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as VerdictHandler<Event>
                runs(plan, handling).map { run ->
                    val verdict =
                        try {
                            occurrence.decide(plan.onTimeout, expired = { report?.failed = true }) {
                                // The verdict runs outside the chain's context, so the pin comes along here.
                                withContext(handling.pin ?: EmptyCoroutineContext) {
                                    val values = run.resolve() ?: return@withContext pass()
                                    report?.began = true
                                    plan.run(event, values)
                                }
                            }
                        } catch (
                            @Suppress("TooGenericExceptionCaught") failure: Exception,
                        ) {
                            report?.failed = true
                            log.log(Level.WARNING, "A verdict handler failed and counts as a pass.", failure)
                            pass()
                        }
                    Ranked(verdict, run.priority)
                }
            }
        return merge(event, ranked)
    }

    private suspend fun after(
        handling: Handling,
        decision: Decision<*>,
        lineage: Lineage,
        report: Report? = null,
    ) = withContext(ChainEmitter(handling.published, lineage) + (handling.pin ?: EmptyCoroutineContext)) {
        val source = handling.event
        decision.followUps.forEach { followUp ->
            try {
                handling.pin?.check(content)
                report?.began = true
                followUp()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (
                @Suppress("TooGenericExceptionCaught") failure: Exception,
            ) {
                report?.failed = true
                log.log(Level.WARNING, "A follow up of ${source::class.simpleName} failed.", failure)
            }
        }
        val event = decision.outcome.event
        afters
            .filter { it.takes(event) && (decision.outcome is Outcome.Allowed || Param.Outcome in it.params) }
            .forEach { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as AfterHandler<Event>
                runs(plan, handling.decided(event, decision.outcome)).forEach { run ->
                    try {
                        val values = run.resolve() ?: return@forEach
                        report?.began = true
                        plan.run(event, values)
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (
                        @Suppress("TooGenericExceptionCaught") failure: Exception,
                    ) {
                        report?.failed = true
                        log.log(Level.WARNING, "An after handler on ${source::class.simpleName} failed.", failure)
                    }
                }
            }
    }

    /**
     * Where the handlers of one chain emit: each event starts a chain of its own, and links resolve against [published],
     * the publication the chain started with. Everything it starts gets the chain's [lineage].
     */
    internal inner class ChainEmitter(
        val published: EngineContent,
        private val lineage: Lineage,
    ) : Emitter {
        suspend fun chat(subject: Identity): HasChat? {
            val plan =
                RuleBindings(providers).link(
                    listOf(RuleInput("chat", typeOf<HasChat?>())),
                    listOf(RuleSlot("subject", subject::class.ruleType()), *RunReads.slots),
                )
            return plan.resolve(runReads().slots + ("subject" to subject))?.single() as? HasChat
        }

        override fun emit(event: Event) = this@EventRuntime.emit(event, lineage)

        override suspend fun send(
            event: Event,
            to: SendTo,
        ): SendResult {
            val delivery =
                delivery ?: return SendResult.Refused(EventReason("delivery_unavailable", "This engine sends no events."))
            // An event about nobody happens on this engine.
            val subject = subjectOf(event) ?: graph.state.engine
            return delivery
                .send(event, subject, to, lineage.origin, lineage.publication, within = lineage.claimsOf(subject))
                .await()
        }

        /**
         * Starts each entry of [targets] that [published] holds and that applies to [subject], with [context]; a target
         * listed several times starts that many times.
         */
        suspend fun fire(
            targets: List<ResourceId>,
            context: Context,
            subject: Identity,
        ) {
            // A start has no cause of its own: whoever caused the event did not ask for the entries behind it.
            val started = lineage.copy(origin = null)
            val repeats = HashMap<ResourceIdentity<*>, Int>()
            targets
                .map {
                    ResourceIdentity<Entry>(
                        it,
                    )
                }.mapNotNull(published::entry)
                .filter { graph.await(AppliesTo(it.id, subject)) }
                .forEach { linked ->
                    val repeat = repeats.getOrDefault(linked.id, 0)
                    repeats[linked.id] = repeat + 1
                    start(TriggeredEvent(linked.id, linked.entry, subject), context, repeat, started)
                }
        }
    }

    private inner class Run(
        val values: List<Any?>,
        val priority: Int,
        val context: EventBindings.BindingContext,
        val pin: PublicationPin?,
        val valid: suspend () -> Boolean,
    ) {
        suspend fun resolve(): List<Any?>? {
            val supplied =
                graph.resolveInputs {
                    if (valid()) context.resolve(context.layout.scopeValues(values)) else null
                } ?: return null
            pin?.check(content)
            return values.toMutableList().also { resolved ->
                context.layout.indices.zip(supplied).forEach { (index, value) ->
                    resolved[index] =
                        value
                }
            }
        }
    }

    /** One occurrence the handlers run for: the [event], what raised it, its outcome once decided, and the chain's state. */
    private class Handling(
        val event: Event,
        val origin: Origin?,
        val outcome: Outcome<*>?,
        val context: Context,
        val published: EngineContent,
        /** What the occurrence is held to when it is for one publication; else its rules read what is applied then. */
        val pin: PublicationPin?,
    ) {
        /** This occurrence for the after handlers: [event] as the verdicts left it, and their [outcome]. */
        fun decided(
            event: Event,
            outcome: Outcome<*>,
        ) = Handling(event, origin, outcome, context, published, pin)
    }

    private val Handling.reader: ResourceReader get() = pin?.let(graph::pinned) ?: graph.reader

    /**
     * Every run of [plan] for [event]: one per subject (the event's own, or each queried identity for an event without
     * one), and per subject one per combination of resolved parameters.
     */
    private fun runs(
        plan: HandlerPlan<*>,
        handling: Handling,
    ): List<Run> {
        val shape = shapes[handling.event::class]
        val layout = bindings.availableLayout(plan, shape) ?: return emptyList()
        return layout
            .contexts(
                subjectOf(handling.event),
                graph.read(HeldSubjects),
                graph.state.engine,
                runReads(),
                handling.event,
                identitiesOf(handling.event),
            ).flatMap { context -> runs(plan, handling, context) }
    }

    /** Every combination of resolved parameters for [subject]: one run per candidate, none when a required one is missing. */
    private fun runs(
        plan: HandlerPlan<*>,
        handling: Handling,
        context: EventBindings.BindingContext,
    ): List<Run> {
        val subject = context.subject
        val live = liveKeyOf(handling.event)
        val combinations =
            plan
                .candidateCombinations { param ->
                    val about = if (param.ofEvent) handling.event::class else null
                    handling.published
                        .entries(
                            param.entry,
                            about,
                        ).filter { param.matches(it, (handling.event as? SubscribedEvent<*>)?.subscription) }
                        .filter { live == null || live.names(it.id, param) }
                }.map { selected ->
                    plan.params.mapIndexed { index, param ->
                        when (param) {
                            is Param.Identity, is Param.Value -> {
                                null
                            }

                            is Param.Candidate -> {
                                selected[index]?.let {
                                    Candidate(
                                        it.id,
                                        it.entry,
                                        it.priority,
                                        subject,
                                        handling.context,
                                        handling.reader,
                                    )
                                }
                            }

                            else -> {
                                resolve(param, handling, subject)
                            }
                        }
                    }
                }.filter { values ->
                    plan.params.zip(values).all { (param, value) ->
                        param is Param.Identity || param is Param.Value ||
                            param.optional ||
                            value != null
                    }
                }
        return combinations.map { values ->
            Run(values, values.filterIsInstance<Candidate<*>>().maxOfOrNull { it.priority } ?: EXTENSION_PRIORITY, context, handling.pin) {
                plan.params.zip(values).all { (param, value) ->
                    applies(param, value, handling, subject)
                }
            }
        }
    }

    /** The live value a lifecycle [event] is about, with its shape, or null for any other event. */
    private fun liveKeyOf(event: Event): LiveSubject? {
        val value =
            when (event) {
                is Added<*> -> event.value
                is Changed<*> -> event.new
                is Removed<*> -> event.value
                else -> null
            } as? Live ?: return null
        val declaration = ((event as SubscribedEvent<*>).subscription as StoredSubscription).declaration
        return parts.values.live
            .firstOrNull { it.declaration == declaration }
            ?.let { LiveSubject.of(it, value) }
    }

    private suspend fun applies(
        param: Param,
        value: Any?,
        handling: Handling,
        subject: Identity?,
    ): Boolean =
        when {
            param is Param.Candidate && value is Candidate<*> -> {
                val current = (if (handling.pin == null) content else handling.published).entry(value.resource)
                current != null && param.entry.isInstance(current.entry) &&
                    param.matches(current, (handling.event as? SubscribedEvent<*>)?.subscription) &&
                    graph.await(AppliesTo(current.id, subject))
            }

            param is Param.Triggered && value is Triggered<*> -> {
                graph.await(AppliesTo(value.resource, subject))
            }

            else -> {
                true
            }
        }

    private fun resolve(
        param: Param,
        handling: Handling,
        subject: Identity?,
    ): Any? =
        when (param) {
            is Param.Identity, is Param.Value -> {
                error("Value inputs resolve through the binding plan")
            }

            is Param.Triggered -> {
                // The entry as the publication applied now holds it: a start whose entry it no longer holds runs no
                // handler, never one against the publication it fired in.
                (handling.event as? TriggeredEvent<*>)?.let { fired ->
                    handling.published.entry(fired.resource)?.let { now ->
                        Triggered(fired.copy(entry = now.entry), handling.context, handling.reader)
                    }
                }
            }

            is Param.Origin -> {
                handling.origin
            }

            is Param.Outcome -> {
                handling.outcome
            }

            is Param.Subscription -> {
                param.valueFor(handling.event)
            }

            is Param.Candidate -> {
                error("Candidates resolve as runs.")
            }
        }

    @Suppress("UNCHECKED_CAST")
    private fun subjectOf(event: Event): Identity? =
        when (event) {
            is TriggeredEvent<*> -> event.identity
            else -> (shapes[event::class] as EventShape<Event>?)?.subject(event)
        }

    @Suppress("UNCHECKED_CAST")
    private fun identitiesOf(event: Event): Map<String, Identity> =
        (shapes[event::class] as EventShape<Event>?)?.identities(event).orEmpty()

    private fun nameOf(event: Event): String =
        when (event) {
            is TriggeredEvent<*> -> event.entry.name
            else -> event::class.simpleName ?: "event"
        }

    private companion object {
        /** The priority of a handler's verdict when no entry gave it: below every page. */
        const val EXTENSION_PRIORITY = Int.MIN_VALUE

        val NO_RULE = failed("no_rule", "Nothing on the server reacts to this now.")
        val PUBLICATION_CHANGED = failed("publication_changed", "The engine does not run the requested publication.")
        val PUBLICATION_REPLACED =
            failed("publication_replaced", "Another publication replaced the event's while its rules ran. Some may have had an effect.")

        val log: Logger = Logger.getLogger(EventRuntime::class.java.name)
    }
}

/** Only occurrence rules can depend on live settings. A maintained rule must use recorded inputs. */
@OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)
private fun realmSettings(graph: () -> EngineGraph): RuleProvider =
    object : RuleProvider {
        private val settings by lazy { RealmSettings(graph().reader) }
        override val id = "typewriter:realm_settings"
        override val result = typeOf<RealmSettings>()
        override val inputs = emptyList<RuleInput>()
        override val effectful = true

        override fun peek(values: List<Any?>) = RuleAnswer.Ready(settings)

        override suspend fun resolve(values: List<Any?>) = settings
    }
