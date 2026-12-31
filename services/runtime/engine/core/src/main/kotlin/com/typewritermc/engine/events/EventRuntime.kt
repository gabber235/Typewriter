package com.typewritermc.engine.events

import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.append
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.elements.Entry
import com.typewritermc.engine.delivery.Arriving
import com.typewritermc.engine.delivery.Delivery
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.EventTarget
import com.typewritermc.engine.delivery.failed
import com.typewritermc.engine.evidence.EngineEvidence
import com.typewritermc.engine.evidence.EvidenceAdvanced
import com.typewritermc.engine.evidence.NewestEvidence
import com.typewritermc.engine.evidence.ObservedSubmissions
import com.typewritermc.engine.evidence.OccurrenceEvidence
import com.typewritermc.engine.evidence.OccurrenceName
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
import com.typewritermc.engine.live.ShownOn
import com.typewritermc.engine.live.ShownValues
import com.typewritermc.engine.live.WatchedFormulas
import com.typewritermc.engine.live.live
import com.typewritermc.engine.observation.EngineObservation
import com.typewritermc.engine.observation.ObservationTarget
import com.typewritermc.engine.observation.OwnAnswers
import com.typewritermc.engine.overrides.LongerOverrides
import com.typewritermc.engine.session.PresenceFollow
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.sources
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.engine.values.EngineTime
import com.typewritermc.engine.values.EntryValueReader
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.FormulaReadException
import com.typewritermc.engine.values.GraphReader
import com.typewritermc.engine.values.HeldBookConditions
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.engine.values.PublicationPin
import com.typewritermc.engine.values.StoredRows
import com.typewritermc.engine.values.protagonist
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
import com.typewritermc.events.FieldFiller
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HasChat
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.RealmSettings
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
import com.typewritermc.events.Values
import com.typewritermc.events.Verdict
import com.typewritermc.events.VerdictHandler
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.Inspection
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.formula.FilledInputFields
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.InputValueFields
import com.typewritermc.formula.books.CopiedLink
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.RunRefused
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.liveRuleProviders
import com.typewritermc.stored.Added
import com.typewritermc.stored.Because
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.storedRuleProviders
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Clock
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.reflect.KClass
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
 * they emit through [Emitter] is decided and handled in a chain of its own. The entries an event starts through its own
 * links start once for equal events in one tick when the same player caused each; whatever follows from them always runs.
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
 * What it does with each occurrence and why it skips a rule goes to [evidence] as it happens. That reads nothing the
 * runtime did not read for itself, and never changes what follows.
 *
 * Each event is named as it is raised, and keeps its [OccurrenceId] on every engine it reaches. Its entries and the chains
 * it starts roll from that name, whether or not anybody inspects it.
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
    private val evidence: EngineEvidence,
    private val clock: Clock = Clock.systemUTC(),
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
    private val sources = parts.sources + stored?.sources(scope, parts.values.stored) { content.entry(it)?.entry }.orEmpty()
    private val producers =
        LiveProducers(
            liveProducers(),
            parts.values.computed,
            parts.values.derived.map { LiveDerive(it, parts.values.live) } +
                WatchedFormulas.of(parts.values.live) + ShownValues.of(parts.values.live),
            parts.values.live,
        )

    /** Each source's keys, observed so the keys it reads stay demanded. */
    private val keys =
        sources.map { source ->
            ServedKeys(source, parts.handlers.filter { it.serves(source) }, shapes[source.event], bindings)
        }

    /** Follows the clock while the graph demands its time, so content that never reads the clock wakes nothing. */
    private var ticking: Job? = null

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
            clock,
        )
    private val writers = LiveWriters(graph, producers) { EventAbout(subjectOf(it), identitiesOf(it)) }
    private val rechecks = Rechecks(graph)
    private val content: EngineContent get() = graph.state.content
    private val presence = PresenceFollow()
    private val sessions = SessionEvents(graph, parts.handlers, bindings, shapes, ::wants, fire = ::startHere)

    private val liveEvents =
        LiveEvents(
            graph,
            (afters + verdicts).live(parts.values.live),
            bindings,
            shapes,
            ShownOn(parts.values.live, clock, scope, rechecks::request),
            fire = ::tellNow,
        )

    private val telling = stored?.telling(graph)
    private val longer = LongerOverrides(graph, clock, scope, rechecks::request)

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
                override val published get() = content

                override fun subjectOf(event: Event) = this@EventRuntime.subjectOf(event)

                override fun raised(
                    event: Event,
                    lineage: Lineage,
                    action: Boolean,
                ) = this@EventRuntime.raised(event, lineage, action)

                override fun refused(
                    delivery: Delivery,
                    why: Delivered.Failed,
                ) = received(delivery).record(EvidenceStep.Dropped, why.reason.code)

                override fun deliver(
                    delivery: Delivery,
                    guard: suspend () -> Delivered.Failed?,
                ) = this@EventRuntime.deliver(delivery, guard)

                override suspend fun awaitStored(change: Long) {
                    stored?.awaitSeen(change)
                }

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
                    id: OccurrenceId,
                    event: Event,
                    origin: Origin?,
                    source: EngineId,
                ) = this@EventRuntime.observed(id, event, origin, source)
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

    /** Whether a look at the newest evidence is on its way. */
    private val hinting = AtomicBoolean()

    init {
        val sampled = if (chains.ticked) emptyList() else listOf(::sampleOnWorker)
        answering = graph.answerOn(scope, rechecks::during)
        rechecks.start(
            scope,
            sampled + listOf({ demandAnew(graph) }, longer::settle, liveEvents::settle) +
                listOfNotNull(telling?.let { it::settle }, observation?.let { it::settle }),
        )
        evidence.moved = ::followEvidence
    }

    /**
     * Makes [published] the content every following occurrence sees, in one advance of the engine graph, and finds each
     * source's keys again.
     */
    fun publish(published: EngineContent) =
        change {
            graph.state.copy(content = published).requireConfigurations()
            graph.publish(published)
            served.values.forEach(Served::published)
            stored?.publish(published.values)
        }

    private fun change(advance: () -> Unit) {
        synchronized(this) { advance() }
        if (ticks?.owned == true) demandHere() else demandAnew(graph)
        rechecks.request()
    }

    /** Brings what the graph keeps by the clock up to date. The runtime calls it each second while something reads it. */
    fun tick() = change(graph::tick)

    /** Ticks as each second of the clock begins. */
    private suspend fun followClock() {
        while (true) {
            // An idle timer: waiting out the second does no work.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(MILLIS_PER_SECOND - Math.floorMod(clock.millis(), MILLIS_PER_SECOND))
            tick()
        }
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
        val newest = newestEvidence()
        write(if (newest.isEmpty()) due.samples else due.samples + newest)
        due.cancelled?.let { throw it }
    }

    /** The newest record of each inspection something follows. Without a follower it costs one lookup. */
    private fun newestEvidence(): Map<LiveKey<*>, LiveSample> {
        val followed = writers.demanded(NewestEvidence.DECLARATION).associateWith { it.identities.getValue("inspection") as Inspection }
        if (followed.isEmpty()) return emptyMap()
        val newest = evidence.newest(followed.values)
        val state = graph.state
        return followed.mapValues { (key, inspection) ->
            val answer =
                newest[inspection]?.let { LiveAnswer.Present(EvidenceAdvanced(holding.engine, inspection, it)) }
                    ?: LiveAnswer.Absent(Because.Value)
            LiveSample(answer, state.arrivals.of(key.identities.values))
        }
    }

    /** An engine without ticks has no moment to look at the evidence of its own accord, so what moved asks for one. */
    private fun followEvidence() {
        if (chains.ticked || !writers.wants(NewestEvidence.DECLARATION) || !hinting.compareAndSet(false, true)) return
        scope.launch {
            // Nothing of the game waits for this.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(evidence.limits.hint)
            hinting.set(false)
            rechecks.request()
        }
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
    fun expire() {
        graph.expire()
        evidence.expire()
    }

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
        if (EngineTime in opened) ticking = scope.launch { followClock() }
        if (EngineTime in closed) ticking?.cancel()
        val sources = (opened + closed).filterIsInstance<Serves>().mapTo(linkedSetOf()) { it.source }
        sources.forEach { source ->
            val gained = opened.filterIsInstance<Serves>().filter { it.source == source }.mapTo(linkedSetOf()) { it.key }
            val lost = closed.filterIsInstance<Serves>().filter { it.source == source }.mapTo(linkedSetOf()) { it.key }
            val open = served[source] ?: source.serveWith().also { served[source] = it }
            open.change(gained, lost)
            if (open.isIdle) served.remove(source)?.serving?.close()
        }
    }

    @Synchronized
    override fun close() {
        evidence.moved = {}
        window.close()
        sampling.close()
        rechecks.close()
        answering.close()
        liveEvents.close()
        telling?.close()
        longer.close()
        following.close()
        reading.cancel()
        sessions.close()
        expiring.cancel()
        ticking?.cancel()
        providerChanges.forEach(Job::cancel)
        observers.forEach(AutoCloseable::close)
        served.values.forEach { it.serving.close() }
        served.clear()
    }

    /** An open source, with each key it serves and the subscription it was last told for it. */
    private inner class Served(
        private val subscription: KClass<*>,
        val serving: Serving<Any>,
    ) {
        /** Null while the source was not told of a key yet, since the publication does not hold its entry. */
        private val told = LinkedHashMap<EventKey, Any?>()
        val isIdle: Boolean get() = told.isEmpty()

        fun change(
            gained: Set<EventKey>,
            lost: Set<EventKey>,
        ) {
            val closed = lost.filterTo(linkedSetOf()) { told.remove(it) != null }
            gained.forEach { told.putIfAbsent(it, null) }
            tell(gained, closed)
        }

        /** Tells the source of the entries it serves that are not as it knows them. */
        fun published() = tell(told.keys.filter { it.resource != null }, emptySet())

        private fun tell(
            keys: Collection<EventKey>,
            closed: Set<EventKey>,
        ) {
            val opened = LinkedHashMap<EventKey, Any>()
            keys.forEach { key -> now(key)?.takeIf { it != told[key] }?.let { opened[key] = it } }
            told += opened
            if (opened.isNotEmpty() || closed.isNotEmpty()) serving.changed(opened, closed)
        }

        private fun now(key: EventKey): Any? {
            val resource = key.resource ?: return key.subscription
            return content.entry(resource)?.entry?.takeIf(subscription::isInstance)
        }
    }

    private fun <E : Event, S : Any> Source<E, S>.serveWith(): Served {
        @Suppress("UNCHECKED_CAST")
        return Served(subscription, open(sink()) as Serving<Any>)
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
        event.namingItsEntry()
        val subject = subjectOf(event)
        val raised = raised(event, lineage)
        val context = occurring(event, raised)
        val nobodyElse = subject == null || subject == lineage.here || subject == lineage.everywhere || subject == holding.engine
        if (nobodyElse || delivery == null) return start(event, context, lineage, raised)
        // Whom it runs for here is whom the other engines need not run it for, wherever they are by then.
        val here =
            holding.select(checkNotNull(subject), lineage.claimsOf(subject)) ?: return disconnected(event, subject, raised)
        if (here.isNotEmpty()) queue(event, context, lineage.about(subject, here).copy(everywhere = subject), raised)
        // A session has one holder, so once it is this engine there is no other to tell.
        if (here.isEmpty() || subject !is Session) forward(event, subject, lineage, here.keys, raised)
    }

    /**
     * Queues a session [event] as a chain on this engine whatever it holds: it runs where its lease fact was seen, so a
     * protagonist's leave runs on the engine that held it last, which no longer holds it.
     */
    private fun startHere(event: Event) = emit(event, Lineage(here = subjectOf(event)))

    /**
     * What a chain about [event] carries when it starts: the event, which happening of it was [raised], and [from] where it
     * came when another engine raised it. The event is also the `event` that the rules on it read, which the steps behind
     * them do not have.
     */
    private fun occurring(
        event: Event,
        raised: OccurrenceEvidence,
        from: EventOrigin? = null,
    ): Context {
        val here =
            Context.EMPTY
                .with(event)
                .with(raised.id)
                .withInput(EVENT, event)
        return if (from == null) here else here.with(from)
    }

    /** As [startHere], without waiting for a tick: [rechecks] finds a change of a live value after the tick it is about. */
    private fun tellNow(event: Event) {
        val lineage = Lineage(here = subjectOf(event))
        val raised = raised(event, lineage)
        queue(event, occurring(event, raised), lineage, raised, now = true)
    }

    /**
     * Queues [event] on this engine only, with the chain's [context] beside it, and drops it when this engine does not
     * hold its subject. With a [key] it merges into a start still parked that has the same, for the same connections, and
     * rolls as that one does. [lineage] is what the chain that starts it hands on.
     */
    private fun start(
        event: Event,
        context: Context,
        lineage: Lineage,
        raised: OccurrenceEvidence,
        key: Any? = null,
    ) {
        val subject = subjectOf(event)
        // What a leave starts about its subject runs whatever this engine holds, and nobody connects as an engine.
        if (subject == null || subject == lineage.here || subject == holding.engine) {
            return queue(event, context, lineage.about(subject, claims = emptyMap()), raised, key)
        }
        val within = lineage.claimsOf(subject)
        val held = holding.select(subject, within) ?: return disconnected(event, subject, raised)
        val claims = within.ifEmpty { held }
        if (claims.isEmpty()) return unheld(event, subject, raised)
        queue(event, context, lineage.about(subject, claims), raised, key)
    }

    /**
     * Sends [event], which runs here for the sessions in [ranFor], to the other holders of [subject], in the order of the
     * calls, and records whoever did not take it.
     */
    private fun forward(
        event: Event,
        subject: Identity,
        lineage: Lineage,
        ranFor: Set<Session>,
        raised: OccurrenceEvidence,
    ) = answered(event, subject, delivery?.forward(event, subject, lineage, ranFor, raised), ranHere = ranFor.isNotEmpty())

    /**
     * Sends the step [event] of a chain, [arriving] with what the chain brings along, to an engine that holds [subject]
     * once the realm decided what this engine stored so far. So it finds there at least what the chain stored.
     */
    private suspend fun leave(
        event: Event,
        subject: Identity,
        lineage: Lineage,
        raised: OccurrenceEvidence,
        arriving: Arriving,
    ) {
        if (delivery == null) return
        val deadline = delivery.deadline()
        // Never less than what the chain had seen when it came here, also when this engine keeps no stored data itself.
        var seen = arriving.context.seen
        val late = delivery.waits.behind(deadline) { seen = maxOf(seen, stored?.settled() ?: 0) }
        if (late != null) return raised.record(EvidenceStep.Dropped, late.reason.code)
        val brought = Arriving(arriving.context.with(Seen(seen)), arriving.published)
        answered(event, subject, delivery.forward(event, subject, lineage, emptySet(), raised, brought, deadline), ranHere = false)
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun answered(
        event: Event,
        subject: Identity,
        sent: Deferred<SendResult>?,
        ranHere: Boolean,
    ) {
        sent?.invokeOnCompletion { failure ->
            when (failure) {
                null -> dropped.forwarded(event, subject, sent.getCompleted(), ranHere)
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
        lineage: Lineage,
        raised: OccurrenceEvidence,
        key: Any? = null,
        now: Boolean = false,
    ) {
        val subject = subjectOf(event)
        val run: suspend () -> Unit = execute@{
            if (subject != null && !holding.stillHolds(lineage.claims)) return@execute disconnected(event, subject, raised)
            val handling = handling(event, lineage, raised, context)
            if (handling == null) {
                raised.record(EvidenceStep.Dropped, EvidenceReasons.PUBLICATION_REPLACED)
                return@execute dropped.replaced(event)
            }
            val decision = decideOn(event, handling)
            wrote(decision.outcome)
            after(handling, decision, lineage)
        }
        if (now) return chains.startNow(subject, nameOf(event), run)
        chains.start(subject, nameOf(event), key?.let { it to lineage.claims }, evidence = raised, run = run)
    }

    private fun disconnected(
        event: Event,
        subject: Identity,
        raised: OccurrenceEvidence,
    ) {
        raised.record(EvidenceStep.Dropped, EvidenceReasons.DISCONNECTED)
        dropped.disconnected(event, subject)
    }

    private fun unheld(
        event: Event,
        subject: Identity,
        raised: OccurrenceEvidence,
    ) {
        raised.record(EvidenceStep.Dropped, EvidenceReasons.UNHELD)
        dropped.unheld(event, subject)
    }

    /** An occurrence this engine raises itself, because of what [lineage] runs for. */
    private fun raised(
        event: Event,
        lineage: Lineage = Lineage.NONE,
        action: Boolean = false,
    ) = evidence.occurrence(evidence.nextId(action), subjectOf(event), event.called(lineage.publication), lineage.causes)

    private fun received(delivery: Delivery) =
        evidence.occurrence(delivery.occurrence, delivery.subject, delivery.event.called(delivery.publication))

    private fun Event.called(publication: String?) =
        OccurrenceName(
            event = this::class.java.name,
            entry = (this as? TriggeredEvent<*>)?.resource?.resource,
            publication = publication ?: content.publication,
            silent = ((this as? SubscribedEvent<*>)?.subscription as? StoredSubscription)?.declaration == NewestEvidence.DECLARATION,
        )

    /** What the rules run with now for [event], or null when the publication of [lineage] is not the applied one. */
    private fun handling(
        event: Event,
        lineage: Lineage,
        raised: OccurrenceEvidence,
        context: Context = occurring(event, raised),
    ): Handling? {
        val published = content
        val pin = lineage.publication?.let(::PublicationPin)
        if (pin?.holds(published) == false) return null
        return Handling(event, lineage.origin, null, context, published, pin, raised.applied(published.publication))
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
        val received = received(delivery)
        received.record(EvidenceStep.Received)
        chains.start(delivery.subject, nameOf(event), evidence = received) {
            try {
                val refusal = guard()
                if (refusal != null) received.record(EvidenceStep.Dropped, refusal.reason.code)
                result.complete(refusal ?: run(event, lineage, received, delivery.brought))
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

    /** Runs [event] of another engine, or the step of a chain that [brought] what the entries before it left. */
    private suspend fun run(
        event: Event,
        lineage: Lineage,
        received: OccurrenceEvidence,
        brought: Context?,
    ): Delivered {
        // A delivery proves the service that sent it and not which engine that is, so what it came from stays unknown.
        val from = if (evidence.raisedHere(received.id)) null else EventOrigin(null)
        val handling = handling(event, lineage, received, brought ?: occurring(event, received, from))
        if (handling == null) {
            received.record(EvidenceStep.Dropped, EvidenceReasons.PUBLICATION_REPLACED)
            return PUBLICATION_CHANGED
        }
        if (event is TriggeredEvent<*> && brought != null) {
            val step = Start(event, brought, repeat = 0)
            val runs = withContext(handling.pin ?: EmptyCoroutineContext) { handling.emitter(lineage).thoseThatRun(listOf(step)) }
            // It was looked at here and no other engine of the player would find otherwise.
            if (runs.isEmpty()) return Delivered.Done
        }
        val report = Report(checkNotNull(delivery) { "Only a delivered event has a sender to report to." })
        val decision = decideOn(event, handling, report)
        wrote(decision.outcome)
        after(handling, decision, lineage, report = report)
        return report.of(decision.outcome, handling.pin?.replaced == true)
    }

    /** What the rules of one delivered occurrence did, for its sender. */
    private class Report(
        private val delivery: EngineDelivery,
    ) : FieldFiller {
        private val given = AtomicReference<Delivered?>(null)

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
                began -> given.get() ?: Delivered.Done
                else -> Delivered.NotHandled
            }

        override fun fill(
            into: BoundPath<*>,
            value: Any?,
        ) = answer(delivery.filled(into, value))

        override fun unavailable(reason: EventReason) = answer(Delivered.Unavailable(reason))

        private fun answer(answer: Delivered) =
            check(given.compareAndSet(null, answer)) { "The field of this event already has its answer." }
    }

    private fun <E : Event> sink(): Sink<E> =
        object : Sink<E> {
            override fun decide(
                event: E,
                origin: Origin?,
                apply: (Outcome<E>) -> Unit,
            ) {
                event.namingItsEntry()
                if (event is com.typewritermc.stored.Removed<*> && event.because == com.typewritermc.stored.Because.Tracking) {
                    startHere(event)
                    return
                }
                val subject = subjectOf(event)
                val claims = subject?.let { holding.select(it) }.orEmpty()
                val received = raised(event)
                received.record(EvidenceStep.Received)
                if (subject != null && subject != holding.engine && claims.isEmpty()) {
                    unheld(event, subject, received)
                    return
                }
                val lineage = Lineage(origin = origin, claims = claims)
                val decision = decideOn(event, checkNotNull(handling(event, lineage, received)))
                apply(decision.outcome)
                wrote(decision.outcome)
                if (subject != null && decision.outcome is Outcome.Allowed) {
                    observation?.raised(received.id.id, decision.outcome.event, subject, claims, origin, graph.quickly)
                }
                if (decision.followUps.isEmpty() && afters.none { it.takes(decision.outcome.event) }) return
                chains.start(subject, nameOf(event), evidence = received) {
                    // A publication can come between the decision and the chain, which runs the content as it is by then.
                    after(checkNotNull(handling(event, lineage, received)), decision, lineage, origin?.principal)
                }
            }
        }

    /**
     * Runs the after handlers here on [event], which a source of the engine [source] raised and allowed, for the connections
     * of its subject this engine holds. Its live values and its outcome belong to that engine.
     */
    private fun observed(
        id: OccurrenceId,
        event: Event,
        origin: Origin?,
        source: EngineId,
    ) {
        val subject = subjectOf(event) ?: return
        val claims = holding.select(subject).orEmpty()
        val received = evidence.occurrence(id, subject, event.called(null))
        received.record(EvidenceStep.Received)
        if (claims.isEmpty()) return unheld(event, subject, received)
        val lineage = Lineage(origin = origin, claims = claims)
        chains.start(subject, nameOf(event), evidence = received) {
            if (!holding.stillHolds(claims)) return@start dropped.disconnected(event, subject)
            val context = occurring(event, received, EventOrigin(Engine(source)))
            val decision = Decision(Outcome.Allowed(event), emptyList())
            after(checkNotNull(handling(event, lineage, received, context)), decision, lineage, origin?.principal)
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
                    var ended: EvidenceStep? = null
                    var why: String? = null
                    val verdict =
                        try {
                            occurrence.decide(
                                plan.onTimeout,
                                expired = {
                                    report?.failed = true
                                    ended = EvidenceStep.TimedOut
                                },
                            ) {
                                // The verdict runs outside the chain's context, so the pin comes along here.
                                withContext(handling.pin ?: EmptyCoroutineContext) {
                                    val values = run.resolve() ?: return@withContext pass()
                                    report?.began = true
                                    run.record(EvidenceStep.Started)
                                    plan.run(event, values).also { run.record(EvidenceStep.Finished) }
                                }
                            }
                        } catch (
                            @Suppress("TooGenericExceptionCaught") failure: Exception,
                        ) {
                            report?.failed = true
                            log.log(Level.WARNING, "A verdict handler failed and counts as a pass.", failure)
                            ended = EvidenceStep.Failed
                            why = failure::class.java.name
                            pass()
                        }
                    // A rule without its inputs told so itself, and its pass is no decision.
                    if (ended != null || !run.skipped) {
                        run.record(ended ?: verdict.step, why)
                    }
                    Ranked(verdict, run.priority)
                }
            }
        return merge(event, ranked).also { decision ->
            if (ranked.isEmpty()) return@also
            when (decision.outcome) {
                is Outcome.Allowed -> handling.evidence.record(EvidenceStep.Allowed)
                is Outcome.Denied -> handling.evidence.record(EvidenceStep.Denied)
            }
        }
    }

    private val Verdict.step: EvidenceStep
        get() =
            when (this) {
                is Verdict.Allow -> EvidenceStep.Allowed
                is Verdict.Deny -> EvidenceStep.Denied
                is Verdict.Change -> EvidenceStep.Changed
                is Verdict.Pass -> EvidenceStep.Passed
            }

    /** Runs [rule], which [record] tells how it went and what became of what it wrote. */
    private suspend fun observed(
        record: (EvidenceStep, String?) -> Unit,
        rule: suspend () -> Unit,
    ) {
        record(EvidenceStep.Started, null)
        try {
            val writes = currentCoroutineContext()[Submissions]
            if (writes == null) rule() else withContext(ObservedSubmissions(writes, record)) { rule() }
        } catch (cancelled: CancellationException) {
            record(EvidenceStep.Cancelled, null)
            throw cancelled
        }
        record(EvidenceStep.Finished, null)
    }

    /** Runs what the verdicts of [decision] left to do once it was made. */
    private suspend fun followUps(
        handling: Handling,
        decision: Decision<*>,
        report: Report?,
    ) {
        decision.followUps.forEach { followUp ->
            try {
                handling.pin?.check(content)
                report?.began = true
                observed({ step, why -> handling.evidence.record(step, why ?: EvidenceReasons.FOLLOW_UP) }) { followUp() }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (
                @Suppress("TooGenericExceptionCaught") failure: Exception,
            ) {
                report?.failed = true
                handling.evidence.record(EvidenceStep.Failed, failure::class.java.name)
                log.log(Level.WARNING, "A follow up of ${handling.event::class.simpleName} failed.", failure)
            }
        }
    }

    /** What runs after [decision], for an event that [causedBy] caused, or that no source here says somebody caused. */
    private suspend fun after(
        handling: Handling,
        decision: Decision<*>,
        lineage: Lineage,
        causedBy: PrincipalId? = null,
        report: Report? = null,
    ) = withContext(
        handling.emitter(lineage, causedBy) +
            (handling.pin ?: EmptyCoroutineContext) + (report ?: EmptyCoroutineContext),
    ) {
        followUps(handling, decision, report)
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
                        observed(run::record) { plan.run(event, values) }
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (
                        @Suppress("TooGenericExceptionCaught") failure: Exception,
                    ) {
                        report?.failed = true
                        run.record(EvidenceStep.Failed, failure::class.java.name)
                        log.log(Level.WARNING, "An after handler on ${handling.event::class.simpleName} failed.", failure)
                    }
                }
            }
    }

    /** Where what runs for this occurrence emits, as the chain of [lineage]. */
    private fun Handling.emitter(
        lineage: Lineage,
        causedBy: PrincipalId? = null,
    ) = ChainEmitter(published, lineage.copy(causes = evidence.asCause()), evidence, reader, causedBy)

    /**
     * Where the handlers of one chain emit: each event starts a chain of its own, and links resolve against [published],
     * the publication the chain started with. Everything it starts gets the chain's [lineage].
     *
     * [causedBy] caused the event these handlers run for, by what they did. It counts for the starts of that event alone, so
     * it is no part of the [lineage]: what those starts lead to and what a handler emits is caused by the chain.
     */
    internal inner class ChainEmitter(
        val published: EngineContent,
        private val lineage: Lineage,
        private val evidence: OccurrenceEvidence,
        private val reader: EntryValueReader,
        private val causedBy: PrincipalId?,
    ) : Emitter {
        /** The publication that is applied now, which the fields of an entry and its links read, however long ago the chain started. */
        val applied: EngineContent get() = content

        suspend fun chat(subject: Identity): HasChat? {
            val plan =
                RuleBindings(providers).link(
                    listOf(RuleInput("chat", typeOf<HasChat?>())),
                    listOf(RuleSlot("subject", subject::class.ruleType()), *RunReads.slots),
                )
            return plan.resolve(runReads().slots + ("subject" to subject))?.single() as? HasChat
        }

        override fun emit(event: Event) {
            requireNoStep(event)
            this@EventRuntime.emit(event, lineage)
        }

        override suspend fun send(
            event: Event,
            to: SendTo,
        ): SendResult {
            requireNoStep(event)
            event.namingItsEntry()
            val delivery =
                delivery ?: return SendResult.Refused(EventReason("delivery_unavailable", "This engine sends no events."))
            // An event about nobody happens on this engine.
            val subject = subjectOf(event) ?: graph.state.engine
            return delivery.send(event, subject, to, lineage).await()
        }

        /**
         * Goes on from [step] through those of [ways] that [pick] takes, of the ones whose link condition is met. All link
         * conditions are read at one moment, then what each link taken fills in, and then all conditions of the entries they
         * lead to, before any entry starts: what one of them does can never open another way that was closed, close one that
         * was open or change what another is given.
         */
        suspend fun goOn(
            step: Values<*>,
            ways: List<Way>,
            pick: Pick = ALL,
        ) {
            val leaving = step as? GoingOn ?: GoingOn(step)
            val possible = ways.map { Exit(leaving, it) }.possible().map { it.way }
            start(pick(possible).map { Exit(leaving, it) }.filledIn())
        }

        /**
         * Goes on from [step] through each of [ways] for each of [players], as [goOn] does for all of them at once: nothing
         * that starts for one of them comes before the conditions for another are read.
         */
        suspend fun goOnForEach(
            step: Values<*>,
            ways: List<Way>,
            players: List<Protagonist>,
        ) {
            val leaving = step as? GoingOn ?: GoingOn(step)
            val each = players.map(leaving::givenTo)
            start(each.flatMap { given -> ways.map { Exit(given, it) } }.possible().filledIn())
        }

        /** Those of these whose link has its condition met. */
        private suspend fun List<Exit>.possible(): List<Exit> =
            whoseConditionIsMet(EvidenceReasons.LINK_CONDITION_NOT_MET) { exit ->
                Condition(exit.leaving, exit.way.at.append(LinkFields.condition.path), exit.way.to.resource, exit.link)
            }

        /**
         * Where these links arrive, with what each fills in for the entry it leads to, all read at one moment. A link that
         * fills in no value for an input that needs one is not followed, and neither is one with a value that cannot be read.
         * A value for an input the entry does not have, such as one it had before, is passed over unread.
         */
        private suspend fun List<Exit>.filledIn(): List<Arrival> {
            val asked = map { exit -> published.chains?.inputs(exit.way.to).orEmpty() }
            val cells =
                map { exit ->
                    val values = exit.way.at.append(LinkFields.values.path)
                    reader.items(exit.leaving, values).map { Cell(exit, values.item(it)) }
                }
            val inputs = together(cells.flatten().map { it.at(FilledInputFields.input.path) }).iterator()
            val given =
                mapIndexed { index, exit ->
                    cells[index].map { cell -> (inputs.next().getOrNull() as String?)?.let(exit.way.input) to cell }.filter { (input, _) ->
                        asked[index].any {
                            it.key ==
                                input
                        }
                    }
                }
            val read = together(given.flatten().map { (_, cell) -> cell.at(InputValueFields.value.path) }).iterator()
            return mapIndexedNotNull { index, exit ->
                val values = given[index].associate { (input, _) -> checkNotNull(input) to read.next() }
                val failure = values.values.firstNotNullOfOrNull { it.exceptionOrNull() }
                val missing = asked[index].any { it.isNeeded && values[it.key]?.getOrNull() == null }
                if (failure == null && !missing) {
                    return@mapIndexedNotNull exit.arriving(asked[index], values.mapValues { it.value.getOrNull() })
                }
                val to = exit.way.to.resource
                failure.recordAt(EvidenceReasons.INPUT_NOT_FILLED_IN, to, exit.leaving.subject, exit.link) {
                    "A value of the way to ${to.value} failed."
                }
                null
            }
        }

        private suspend fun together(places: List<Pair<GoingOn, ValuePath>>): List<Result<Any?>> =
            if (places.isEmpty()) emptyList() else reader.readTogether(places)

        /**
         * The chain where it arrives by this way with [values] for the [asked] inputs of the entry there. It runs for the
         * `protagonist` filled in there, so for nobody when that is empty, and for whom it left for when the entry has no such
         * input.
         */
        private fun Exit.arriving(
            asked: Collection<DeclaredOutput>,
            values: Map<String, Any?>,
        ): Arrival {
            val entry = way.to
            val subject = leaving.subject
            val filled = leaving.context.arrivingAt(entry, values)
            val same = Arrival(entry, filled, subject, leaving.isAnother)
            val protagonist = asked.firstOrNull { it.name == PROTAGONIST } ?: return same
            return when (val given = values[protagonist.key]) {
                null -> Arrival(entry, filled, subject = null)
                !is Protagonist, subject?.protagonist -> same
                else -> Arrival(entry, filled.with(checkNotNull(filled.get(ChainSeed::class)).about(given)), given, isAnother = true)
            }
        }

        /**
         * Starts the entry of each of [arrivals] that [published] holds, that applies to its subject and whose condition is met.
         * One for another player this engine does not hold goes to an engine that does, which asks those two itself.
         * An entry arrived at several times starts that many times, each rolling for itself. Right behind an event that a
         * player caused, a start equal to one of another event they caused in the same tick merges into it and rolls as that
         * one does, on whichever engine it runs.
         */
        suspend fun start(arrivals: List<Arrival>) = startAll(arrivals.throughOutlets())

        /**
         * These, with each arrival at an outlet of a used book replaced by those of the links that the use hangs behind it,
         * as far as these can be followed. The outlet is one step, so whatever leads to it leads to all of them.
         */
        private suspend fun List<Arrival>.throughOutlets(): List<Arrival> =
            flatMap { arrival ->
                val links = published.chains?.behindOutlet(arrival.at) ?: return@flatMap listOf(arrival)
                behind(arrival, links).throughOutlets()
            }

        private suspend fun behind(
            arrival: Arrival,
            links: List<CopiedLink>,
        ): List<Arrival> {
            val path = arrival.at.path.segments
            val around = InstancePath(path.dropLast(1))
            val use = published.entry(ResourceIdentity<Entry>(ResourceId(path.last()), around)) ?: return emptyList()
            // The links are of the use, which knows the outlet as something in the book it is in itself.
            val given = arrival.context.filled[arrival.at].orEmpty()
            val context = arrival.context.arrivingAt(ResourceIdentity<Entry>(arrival.at.resource, around), given)
            val step = Triggered(TriggeredEvent(use.id, use.entry, arrival.subject), context, reader)
            val leaving = GoingOn(step, subject = arrival.subject, isAnother = arrival.isAnother)
            return links
                .mapNotNull { link -> link.at?.let { wayAlong(ValuePath(segments = it.segments.dropLast(1)), link) } }
                .map { Exit(leaving, it) }
                .possible()
                .filledIn()
        }

        private suspend fun startAll(arrivals: List<Arrival>) {
            // A start has no cause of its own: whoever caused the event did not ask for the entries behind it.
            val started = lineage.copy(origin = null)
            val repeats = HashMap<Pair<ResourceIdentity<*>, Identity?>, Int>()
            val (elsewhere, here) =
                arrivals.partition { arrival ->
                    val player = arrival.subject.takeIf { arrival.isAnother && delivery != null }
                    player != null && holding.select(player, lineage.claimsOf(player))?.isEmpty() == true
                }

            fun List<Arrival>.starts() =
                mapNotNull { arrival ->
                    val linked = published.entry(arrival.at)
                    if (linked == null) skipped(arrival.at.resource, EvidenceReasons.ENTRY_NOT_PUBLISHED, arrival.subject)
                    linked?.let { it to arrival }
                }.map { (linked, arrival) ->
                    val context = arrival.context
                    val subject = arrival.subject
                    val seed = checkNotNull(context.get(ChainSeed::class)) { "A chain rolls from the event it began with." }
                    val arrived = linked.id to subject
                    val repeat = repeats.getOrDefault(arrived, 0)
                    repeats[arrived] = repeat + 1
                    val carried = context.forNextStep().with(seed.into(linked.id, repeat))
                    Start(TriggeredEvent(linked.id, linked.entry, subject), carried, repeat)
                }
            thoseThatRun(
                here.starts(),
            ).forEach { start(it.event, it.context, started, raised(it.event, started), it.key(causedBy, started)) }
            elsewhere.starts().forEach { step ->
                val raised = raised(step.event, started)
                chains.start(lineage.here, nameOf(step.event), step.key(causedBy, started), evidence = raised) {
                    val player = checkNotNull(step.event.identity)
                    leave(step.event, player, started, raised, Arriving(step.context, published))
                }
            }
        }

        /** Those of [starts] whose entry applies to its subject and has its condition met, which is asked on the engine that runs it. */
        suspend fun thoseThatRun(starts: List<Start>): List<Start> =
            starts
                .filter { start ->
                    graph.await(AppliesTo(start.event.resource, start.event.identity)).also { applies ->
                        if (!applies) skipped(start.event.resource.resource, EvidenceReasons.BOOK_DOES_NOT_APPLY, start.event.identity)
                    }
                }.whoseConditionIsMet(EvidenceReasons.CONDITION_NOT_MET) { start ->
                    val entry = Triggered(start.event, start.context, reader)
                    Condition(entry, TriggerableFields.condition.path, start.event.resource.resource)
                }.filter { start ->
                    // Its action has effects outside the realm, so it does not even begin without what its changes need.
                    val dropped = reader.droppedFor(Triggered(start.event, start.context, reader))
                    if (dropped != null) skipped(start.event.resource.resource, EvidenceReasons.THING_DROPPED, start.event.identity)
                    dropped == null
                }

        /**
         * Records why a way to [entry] ended: with [reason], after this failure when there was one, which [told] says more
         * about. A failure on something that was dropped is none, since anybody can drop a thing while a chain is on its way.
         */
        private fun Throwable?.recordAt(
            reason: String,
            entry: ResourceId,
            subject: Identity?,
            link: ValueLocation?,
            told: () -> String,
        ) {
            val dropped = (this as? FormulaReadException)?.reason is FormulaFailure.Dropped
            val step = if (this == null || dropped) EvidenceStep.Skipped else EvidenceStep.Failed
            val because = if (dropped) EvidenceReasons.THING_DROPPED else reason
            evidence.record(step, because, entry = entry, subject = subject, link = link)
            if (step == EvidenceStep.Failed) log.log(Level.WARNING, told(), this)
        }

        /**
         * Those of these whose [condition] is met, all read at one moment. The others are recorded with [reason]. One that
         * cannot be read is not met either: that way ends, and the ways beside it go on.
         */
        private suspend fun <T> List<T>.whoseConditionIsMet(
            reason: String,
            condition: (T) -> Condition,
        ): List<T> {
            if (isEmpty()) return this
            val conditions = map(condition)
            val answers = reader.readTogether(conditions.map { it.scope to it.path })
            return filterIndexed { index, _ ->
                val asked = conditions[index]
                val failure = answers[index].exceptionOrNull()
                val met = answers[index].getOrNull() == true
                if (!met) {
                    failure.recordAt(reason, asked.entry, asked.scope.subject, asked.link) {
                        "The condition of the way to ${asked.entry.value} failed."
                    }
                }
                met
            }
        }

        /** A step runs with what the entries before it gave, which an event raised by itself does not bring along. */
        private fun requireNoStep(event: Event) =
            require(event !is TriggeredEvent<*>) { "The step ${nameOf(event)} runs through a link into it, never as an event of its own." }

        /** Records that [entry] was refused at [stage]. Why is a text for people, so only the stage is told. */
        fun refused(
            entry: ResourceIdentity<*>,
            stage: RefusalStage,
            subject: Identity?,
        ) {
            val reason =
                when (stage) {
                    RefusalStage.Action -> EvidenceReasons.ACTION_REFUSED
                    RefusalStage.Changes -> EvidenceReasons.CHANGES_REFUSED
                }
            evidence.record(EvidenceStep.Refused, reason, entry = entry.resource, subject = subject)
        }

        private fun skipped(
            target: ResourceId,
            why: String,
            subject: Identity?,
        ) = evidence.record(EvidenceStep.Skipped, why, entry = target, subject = subject)
    }

    /** One [way] out of an entry, for whom and with what a chain is [leaving] by it. */
    private class Exit(
        val leaving: GoingOn,
        val way: Way,
    ) {
        val link: ValueLocation get() = ValueLocation.of(leaving.resource.resource.toSkir(), way.at)
    }

    /** What the link of [exit] fills in for one input, stored at [path]. */
    private class Cell(
        private val exit: Exit,
        private val path: ValuePath,
    ) {
        fun at(field: ValuePath): Pair<GoingOn, ValuePath> = exit.leaving to path.append(field)
    }

    /** A chain about to go on [at] an entry for [subject], or for nobody, with all it carries and what is filled in there. */
    internal class Arrival(
        val at: ResourceIdentity<Entry>,
        val context: Context,
        val subject: Identity?,
        /** Whether the link brings the chain to another player than the one it ran for. */
        val isAnother: Boolean = false,
    )

    /** An entry about to start, with what it starts with. */
    internal class Start(
        val event: TriggeredEvent<*>,
        val context: Context,
        val repeat: Int,
    ) {
        /**
         * What two starts in one tick have the same when they are one: the same player [caused][causedBy] the events right
         * before them, and they are equal, where [repeat] counts the earlier ones of one event. Null when each of them runs.
         */
        fun key(
            causedBy: PrincipalId?,
            lineage: Lineage,
        ): Any? = causedBy?.let { listOf(it, event, context.carried, repeat, lineage.publication, lineage.claims) }
    }

    /** The condition at [path] of [scope], on the way to [entry] and, when it is one of a [link], of that link. */
    private class Condition(
        val scope: Values<*>,
        val path: ValuePath,
        val entry: ResourceId,
        val link: ValueLocation? = null,
    )

    private inner class Run(
        val plan: HandlerPlan<*>,
        val values: List<Any?>,
        val context: EventBindings.BindingContext,
        val handling: Handling,
        /** Why the rule may not run now after all, or null when it may. */
        val blocked: suspend () -> String?,
    ) {
        val priority: Int = values.filterIsInstance<Candidate<*>>().maxOfOrNull { it.priority } ?: EXTENSION_PRIORITY
        private val pin: PublicationPin? get() = handling.pin

        /** Whether [resolve] found that the rule does not run. */
        @Volatile
        var skipped = false
            private set

        fun record(
            step: EvidenceStep,
            why: String? = null,
        ) = handling.evidence.record(step, why, plan, entryOf(values) ?: handling.evidence.what.entry, context.subject)

        suspend fun resolve(): List<Any?>? {
            var why: String? = null
            val supplied =
                graph.resolveInputs {
                    why = blocked()
                    if (why == null) context.resolve(context.layout.scopeValues(values)) else null
                }
            if (supplied == null) {
                skipped = true
                record(EvidenceStep.Skipped, why ?: EvidenceReasons.MISSING_INPUT)
                return null
            }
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
        val evidence: OccurrenceEvidence,
    ) {
        /** This occurrence for the after handlers: [event] as the verdicts left it, and their [outcome]. */
        fun decided(
            event: Event,
            outcome: Outcome<*>,
        ) = Handling(event, origin, outcome, context, published, pin, evidence)
    }

    private val Handling.reader: EntryValueReader get() = pin?.let(graph::pinned) ?: graph.reader

    /**
     * Every run of [plan] for [event]: one per subject (the event's own, or each queried identity for an event without
     * one), and per subject one per combination of resolved parameters.
     */
    private fun runs(
        plan: HandlerPlan<*>,
        handling: Handling,
    ): List<Run> {
        val shape = shapes[handling.event::class]
        val layout = bindings.availableLayout(plan, shape)
        if (layout == null) {
            handling.evidence.record(EvidenceStep.Skipped, EvidenceReasons.NOT_AVAILABLE_HERE, plan)
            return emptyList()
        }
        return layout
            .contexts(
                subjectOf(handling.event),
                // A step runs for the player its link filled in, so one for nobody never runs for whoever is here.
                if (handling.event is TriggeredEvent<*>) emptySet() else graph.read(HeldSubjects),
                graph.state.engine,
                runReads(),
                handling.event,
                identitiesOf(handling.event),
            ).ifEmpty {
                handling.evidence.record(EvidenceStep.Skipped, EvidenceReasons.NOBODY_HERE, plan)
                emptyList()
            }.flatMap { context -> runs(plan, handling, context) }
    }

    /** Every combination of resolved parameters for [subject]: one run per candidate, none when a required one is missing. */
    private fun runs(
        plan: HandlerPlan<*>,
        handling: Handling,
        context: EventBindings.BindingContext,
    ): List<Run> {
        val subject = context.subject
        val selections = handling.candidates(plan)
        if (selections.isEmpty()) {
            handling.evidence.record(EvidenceStep.Skipped, EvidenceReasons.NO_ENTRY, plan, subject = subject)
        }
        val combinations =
            selections
                .map { selected ->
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
                    val missing =
                        plan.params.zip(values).firstOrNull { (param, value) ->
                            param !is Param.Identity && param !is Param.Value && !param.optional && value == null
                        }
                    if (missing != null) {
                        handling.evidence.record(
                            EvidenceStep.Skipped,
                            missing.first.whenMissing,
                            plan,
                            entryOf(values) ?: handling.evidence.what.entry,
                            subject,
                        )
                    }
                    missing == null
                }
        return combinations.map { values ->
            Run(plan, values, context, handling) {
                plan.params.zip(values).firstNotNullOfOrNull { (param, value) -> blocks(param, value, handling, subject) }
            }
        }
    }

    private fun Handling.candidates(plan: HandlerPlan<*>): List<Map<Int, PublishedEntry<*>?>> {
        val live = liveKeyOf(event)
        return plan.candidateCombinations { param ->
            val about = if (param.ofEvent) event::class else null
            published
                .entries(param.entry, about)
                .filter { param.matches(it, event) }
                .filter { live == null || live.names(it.id, param) }
        }
    }

    private val Param.whenMissing: String
        get() =
            when (this) {
                is Param.Origin -> EvidenceReasons.MISSING_ORIGIN
                is Param.Triggered -> EvidenceReasons.ENTRY_NOT_PUBLISHED
                else -> EvidenceReasons.MISSING_INPUT
            }

    /** The entry a rule with [values] runs for: the first it asks for. */
    private fun entryOf(values: List<Any?>): ResourceId? =
        values.firstNotNullOfOrNull { value ->
            when (value) {
                is Candidate<*> -> value.resource.resource
                is Triggered<*> -> value.resource.resource
                else -> null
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

    /** Why [value] keeps the rule from running for [subject] now, or null when it does not. */
    private suspend fun blocks(
        param: Param,
        value: Any?,
        handling: Handling,
        subject: Identity?,
    ): String? =
        when {
            param is Param.Candidate && value is Candidate<*> -> {
                val current = (if (handling.pin == null) content else handling.published).entry(value.resource)
                val published =
                    current != null && param.entry.isInstance(current.entry) &&
                        param.matches(current, handling.event)
                if (published) bookBlocks(current.id, subject) else EvidenceReasons.ENTRY_NOT_PUBLISHED
            }

            param is Param.Triggered && value is Triggered<*> -> {
                bookBlocks(value.resource, subject)
            }

            else -> {
                null
            }
        }

    private suspend fun bookBlocks(
        entry: ResourceIdentity<*>,
        subject: Identity?,
    ): String? = EvidenceReasons.BOOK_DOES_NOT_APPLY.takeUnless { graph.await(AppliesTo(entry, subject)) }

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
                param.valueFor(handling.event, handling.published)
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
        /** The priority of a handler's verdict when no entry gave it: below every entry. */
        const val EXTENSION_PRIORITY = Int.MIN_VALUE

        val NO_RULE = failed("no_rule", "Nothing on the server reacts to this now.")
        val PUBLICATION_CHANGED = failed("publication_changed", "The engine does not run the requested publication.")
        val PUBLICATION_REPLACED =
            failed("publication_replaced", "Another publication replaced the event's while its rules ran. Some may have had an effect.")

        const val MILLIS_PER_SECOND = 1_000L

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
