package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.EventTarget
import com.typewritermc.engine.session.PresenceFollow
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.sources
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.engine.values.FollowedSessions
import com.typewritermc.engine.values.HeldBookConditions
import com.typewritermc.engine.values.HeldSubjects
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
import com.typewritermc.events.VerdictHandler
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.StoredReads
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.storedRuleProviders
import com.typewritermc.types.ResourceId
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.reflect.typeOf

/** The engine parts the event runtime is built from, as the engine's Koin finds them. */
class EventParts(
    val handlers: List<HandlerPlan<*>>,
    val shapes: List<EventShape<*>>,
    val sources: List<Source<*, *>>,
    val providers: List<RuleProvider>,
    val storedShapes: List<StoredShape<*>> = emptyList(),
)

/**
 * Runs handlers for every occurrence on one engine. A source's occurrence is decided inline: each verdict handler runs
 * once per combination of its resolved parameters, the verdicts merge into one outcome, and the source applies it
 * before [Sink.decide] returns. Its follow ups and after handlers run as one chain of its subject on [chains]; an event
 * they emit through [Emitter] is decided and handled in a chain of its own, and a start fired into an entry merges with
 * an equal start still parked.
 *
 * An occurrence about a subject this engine does not hold ([holding]) runs no handler here. An emitted event goes to the
 * engines that hold its subject ([EngineDelivery]); a source's occurrence, a start of an entry, and an event nobody
 * holds the subject of are dropped, and [DroppedEvents] logs and counts each on the runtime's telemetry. Occurrences without a subject, or about an engine, always run. A core session event runs where its lease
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
    scope: CoroutineScope,
    grace: DemandGrace,
    ticks: TickEnds? = null,
    private val stored: EngineStoredData? = null,
    private val delivery: EngineDelivery? = null,
) : AutoCloseable {
    private val window = VerdictWindow(ticks)
    private val dropped = DroppedEvents(openTelemetry)
    private val shapes = parts.shapes.associateBy { it.event }
    private val verdicts = parts.handlers.filterIsInstance<VerdictHandler<*>>()
    private val afters = parts.handlers.filterIsInstance<AfterHandler<*>>()
    private val served = LinkedHashMap<Source<*, *>, Served>()

    /**
     * The engine graph this runtime reads entries, values, presence and its sources' keys from. It starts with no
     * claims: the first hold brings them, so each session arrives once.
     */
    val graph =
        EngineGraph(
            holding.engine,
            emptyMap(),
            grace.grace,
            DemandListener(::demandChanged),
            grace.time,
        )
    private val providers = parts.providers + storedRuleProviders(parts.storedShapes) + realmSettings(graph)
    private val bindings = EventBindings(providers)
    private val content: EngineContent get() = graph.state.content
    private val presence = PresenceFollow()
    private val sessions = SessionEvents(graph, parts.handlers, bindings, shapes, fire = ::startHere)

    /** Each source's keys, observed so the keys it reads stay demanded. */
    private val keys =
        (parts.sources + stored?.sources(scope, parts.storedShapes).orEmpty()).map { source ->
            ServedKeys(source, parts.handlers.filter { it.serves(source) }, shapes[source.event], bindings)
        }
    private val observers = keys.map(graph::observe) + graph.observe(HeldBookConditions)

    init {
        stored?.attach(graph, ::change)
        delivery?.attach(
            graph,
            object : EventTarget {
                override fun subjectOf(event: Event) = this@EventRuntime.subjectOf(event)

                override fun deliver(
                    event: Event,
                    origin: Origin?,
                    publication: String?,
                ) = this@EventRuntime.deliver(event, origin, publication)
            },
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

    @Synchronized
    private fun change(advance: () -> Unit) {
        advance()
        keys.forEach(graph::read)
        graph.read(HeldBookConditions)
        sessions.settle()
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
        stored?.demandChanged(opened.filterIsInstance<StoredRows>().toSet(), closed.filterIsInstance<StoredRows>().toSet())
        // The rows of a follow that closes go once the reader half reports it closed, in order with what it reported.
        presence.open(opened.filterIsInstance<FollowedSessions>().mapTo(linkedSetOf()) { it.protagonist })
        presence.close(closed.filterIsInstance<FollowedSessions>().mapTo(linkedSetOf()) { it.protagonist })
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
    private fun HandlerPlan<*>.serves(source: Source<*, *>): Boolean {
        if (this is StoredHandler<*> || !event.java.isAssignableFrom(source.event.java)) return false
        val type = subscription?.type ?: Unit::class
        return source.subscription.java.isAssignableFrom(type.java)
    }

    /**
     * Queues [event] as a chain: it is decided on the chain's worker, then its follow ups and after handlers run there.
     * An event about a subject this engine does not hold goes to every engine that does.
     */
    fun emit(event: Event) = start(event, Context.EMPTY.with(event), repeat = 0, here = null)

    /**
     * Queues a session [event] as a chain on this engine whatever it holds: it runs where its lease fact was seen, so a
     * protagonist's leave runs on the engine that held it last, which no longer holds it.
     */
    private fun startHere(event: Event) = start(event, Context.EMPTY.with(event), repeat = 0, here = subjectOf(event))

    /**
     * Queues [event] with the chain's [context] beside it, as [emit] does. A start fired into an entry merges into an
     * equal start with an equal context still parked, except that [repeat], the count of earlier equal starts in the
     * same fire, keeps each repeat a run of its own. An event about [here], the subject of a chain that runs here
     * whatever this engine holds, runs here too, so what such a chain fires and emits for its subject follows it.
     */
    internal fun start(
        event: Event,
        context: Context,
        repeat: Int,
        here: Identity?,
    ) {
        val subject = subjectOf(event)
        if (subject != null && subject != here && !holding.holds(subject)) {
            if (delivery == null || event is TriggeredEvent<*>) return dropped.unheld(event, subject)
            // Sent before the chain starts, so events reach another engine in the order they were emitted.
            val sent = delivery.send(event, subject, SendTo.Every, origin = null, publication = null)
            chains.start(subject, nameOf(event)) { dropped.forwarded(event, subject, sent.await()) }
            return
        }
        val key = if (event is TriggeredEvent<*>) Triple(event, context, repeat) else null
        chains.start(subject, nameOf(event), key) {
            val published = content
            after(event, null, context, decideOn(event, null, context, published), published, subject.takeIf { it == here })
        }
    }

    /**
     * Queues [event] as a chain whatever this engine holds by then, and tells how it ended. With a [publication] the
     * chain only runs when that one is applied as it starts, and it keeps to it.
     */
    private fun deliver(
        event: Event,
        origin: Origin?,
        publication: String?,
    ): Deferred<Delivered> {
        val result = CompletableDeferred<Delivered>()
        chains.start(subjectOf(event), nameOf(event)) {
            try {
                val published = content
                if (publication != null && published.publication != publication) {
                    val reason = EventReason("publication_changed", "The engine does not run the requested publication.")
                    result.complete(Delivered.Failed(reason))
                    return@start
                }
                val context = Context.EMPTY.with(event)
                val report = Report()
                val decision = decideOn(event, origin, context, published, report)
                after(event, origin, context, decision, published, report = report)
                result.complete(report.of(decision.outcome))
            } finally {
                // The chain failed or the engine stops: what ran before that is not known.
                result.complete(Delivered.Unknown)
            }
        }
        return result
    }

    /** What the rules of one delivered occurrence did, for its sender. */
    private class Report {
        @Volatile
        var ran = false

        @Volatile
        var failed = false

        fun of(outcome: Outcome<*>): Delivered =
            when {
                outcome is Outcome.Denied -> Delivered.Denied(outcome.reason)
                failed -> Delivered.Failed(EventReason("rule_failed", "A rule failed on the event."))
                ran -> Delivered.Done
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
                if (subject != null && !holding.holds(subject)) {
                    dropped.unheld(event, subject)
                    return
                }
                val published = content
                val context = Context.EMPTY.with(event)
                val decision = decideOn(event, origin, context, published)
                apply(decision.outcome)
                if (decision.followUps.isEmpty() && afters.none { it.accepts(decision.outcome.event) }) return
                chains.start(subject, nameOf(event)) { after(event, origin, context, decision, published) }
            }
        }

    private fun <E : Event> decideOn(
        event: E,
        origin: Origin?,
        context: Context,
        published: EngineContent,
        report: Report? = null,
    ): Decision<E> {
        val occurrence = window.occurrence()
        val ranked =
            verdicts.filter { it.accepts(event) }.flatMap { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as VerdictHandler<Event>
                runs(plan, Handling(event, origin, null, context, published)).map { run ->
                    val verdict =
                        try {
                            occurrence.decide(plan.onTimeout) {
                                val values = run.resolve() ?: return@decide pass()
                                report?.ran = true
                                plan.run(event, values)
                            }
                        } catch (
                            @Suppress("TooGenericExceptionCaught") failure: Exception,
                        ) {
                            log.log(Level.WARNING, "A verdict handler failed and counts as a pass.", failure)
                            pass()
                        }
                    Ranked(verdict, run.priority)
                }
            }
        return merge(event, ranked)
    }

    private suspend fun <E : Event> after(
        source: E,
        origin: Origin?,
        context: Context,
        decision: Decision<E>,
        published: EngineContent,
        here: Identity? = null,
        report: Report? = null,
    ) = withContext(ChainEmitter(published, here, origin)) {
        decision.followUps.forEach { followUp ->
            report?.ran = true
            try {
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
            .filter { it.accepts(event) && (decision.outcome is Outcome.Allowed || Param.Outcome in it.params) }
            .forEach { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as AfterHandler<Event>
                runs(plan, Handling(event, origin, decision.outcome, context, published)).forEach { run ->
                    try {
                        val values = run.resolve() ?: return@forEach
                        report?.ran = true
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
     * the publication the chain started with. A chain that runs here whatever this engine holds keeps [here], its
     * subject, so what it starts for that subject runs here too. What it sends is caused by [origin], who caused it.
     */
    internal inner class ChainEmitter(
        val published: EngineContent,
        private val here: Identity?,
        private val origin: Origin?,
    ) : Emitter {
        suspend fun chat(subject: Identity): HasChat? {
            val plan =
                RuleBindings(providers).link(
                    listOf(RuleInput("chat", typeOf<HasChat?>())),
                    listOf(RuleSlot("subject", subject::class.ruleType()), StoredReads.slot),
                )
            return plan.resolve(mapOf("subject" to subject, StoredReads.slot.name to EngineStoredReads(graph)))?.single() as? HasChat
        }

        override fun emit(event: Event) = start(event, Context.EMPTY.with(event), repeat = 0, here = here)

        override suspend fun send(
            event: Event,
            to: SendTo,
        ): SendResult {
            val delivery =
                delivery ?: return SendResult.Refused(EventReason("delivery_unavailable", "This engine sends no events."))
            // An event about nobody happens on this engine.
            val subject = subjectOf(event) ?: graph.state.engine
            return delivery.send(event, subject, to, origin, publication = null).await()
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
                    start(TriggeredEvent(linked.id, linked.entry, subject), context, repeat, here)
                }
        }
    }

    private inner class Run(
        val values: List<Any?>,
        val priority: Int,
        val context: EventBindings.BindingContext,
        val valid: suspend () -> Boolean,
    ) {
        suspend fun resolve(): List<Any?>? {
            val supplied =
                graph.resolveInputs {
                    if (valid()) context.resolve(context.layout.scopeValues(values)) else null
                } ?: return null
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
    )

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
                EngineStoredReads(graph),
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
        val combinations =
            plan
                .candidateCombinations { param ->
                    val about = if (param.ofEvent) handling.event::class else null
                    handling.published
                        .entries(
                            param.entry,
                            about,
                        ).filter { param.matches(it, (handling.event as? SubscribedEvent<*>)?.subscription) }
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
                                        graph.reader,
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
            Run(values, values.filterIsInstance<Candidate<*>>().maxOfOrNull { it.priority } ?: EXTENSION_PRIORITY, context) {
                plan.params.zip(values).all { (param, value) ->
                    applies(param, value, handling, subject)
                }
            }
        }
    }

    private suspend fun applies(
        param: Param,
        value: Any?,
        handling: Handling,
        subject: Identity?,
    ): Boolean =
        when {
            param is Param.Candidate && value is Candidate<*> -> {
                val current = content.entry(value.resource)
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
                        Triggered(fired.copy(entry = now.entry), handling.context, graph.reader)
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
                (handling.event as? SubscribedEvent<*>)?.subscription?.takeIf { param.type.isInstance(it) }
            }

            is Param.Candidate -> {
                error("Candidates resolve as runs.")
            }
        }

    private fun HandlerPlan<*>.accepts(event: Event): Boolean {
        if (!this.event.isInstance(event)) return false
        val subscription = subscription
        val selected = (event as? SubscribedEvent<*>)?.subscription
        if (subscription != null && !subscription.type.isInstance(selected)) return false
        if (subscription is com.typewritermc.events.HandlerSubscription.Object && subscription.instance != selected) return false
        val entry = entry ?: return true
        return event is TriggeredEvent<*> && entry.isInstance(event.entry)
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

        val log: Logger = Logger.getLogger(EventRuntime::class.java.name)
    }
}

/** Only occurrence rules can depend on live settings. A maintained rule must use recorded inputs. */
@OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)
private fun realmSettings(graph: EngineGraph): RuleProvider =
    object : RuleProvider {
        private val settings = RealmSettings(graph.reader)
        override val id = "typewriter:realm_settings"
        override val result = typeOf<RealmSettings>()
        override val inputs = emptyList<RuleInput>()
        override val effectful = true

        override fun peek(values: List<Any?>) = RuleAnswer.Ready(settings)

        override suspend fun resolve(values: List<Any?>) = settings
    }
