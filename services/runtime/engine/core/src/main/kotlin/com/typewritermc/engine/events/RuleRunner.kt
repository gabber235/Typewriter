package com.typewritermc.engine.events

import com.typewritermc.authoring.BoundPath
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.failed
import com.typewritermc.engine.evidence.ObservedSubmissions
import com.typewritermc.engine.evidence.OccurrenceEvidence
import com.typewritermc.engine.live.ValueKeys
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EntryValueReader
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.engine.values.PublicationPin
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Delivered
import com.typewritermc.events.Emitter
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.EventShape
import com.typewritermc.events.FieldFiller
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.Verdict
import com.typewritermc.events.VerdictHandler
import com.typewritermc.events.pass
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Removed
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.Submissions
import com.typewritermc.types.ResourceId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicReference
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.reflect.KClass

internal val PUBLICATION_CHANGED = failed("publication_changed", "The engine does not run the requested publication.")
private val PUBLICATION_REPLACED =
    failed("publication_replaced", "Another publication replaced the event's while its rules ran. Some may have had an effect.")

/** One occurrence the handlers run for: the [event], what raised it, its outcome once decided, and the chain's state. */
@Suppress("LongParameterList") // Each is one independent fact of one occurrence.
internal class Handling(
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

/** Reads entry values as this occurrence sees them: held to its publication, or as applied now. */
internal fun Handling.readerOn(graph: EngineGraph): EntryValueReader = pin?.let(graph::pinned) ?: graph.reader

/** What the rules of one delivered occurrence did, for its sender. */
internal class Report(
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

    private fun answer(answer: Delivered) = check(given.compareAndSet(null, answer)) { "The field of this event already has its answer." }
}

/** Runs the rules of this engine on one occurrence: its verdict handlers decide it, and its after handlers follow. */
@Suppress("LongParameterList")
internal class RuleRunner(
    private val verdicts: List<VerdictHandler<*>>,
    private val afters: List<AfterHandler<*>>,
    private val window: VerdictWindow,
    private val graph: EngineGraph,
    private val bindings: EventBindings,
    private val shapes: Map<KClass<out Event>, EventShape<*>>,
    private val valueParts: ValueParts,
    private val runReads: () -> RunReads,
    private val subjectOf: (Event) -> Identity?,
    private val identitiesOf: (Event) -> Map<String, Identity>,
) {
    private val content: EngineContent get() = graph.state.content
    private val Handling.reader: EntryValueReader get() = readerOn(graph)

    context(handling: Handling)
    fun <E : Event> decide(
        event: E,
        report: Report? = null,
    ): Decision<E> {
        val occurrence = window.occurrence()
        val ranked =
            verdicts.filter { it.takes(event) }.flatMap { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as VerdictHandler<Event>
                plan.runs().map { run ->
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

    /** Runs what the verdicts of this decision left to do once it was made. */
    context(handling: Handling)
    private suspend fun Decision<*>.runFollowUps(report: Report?) {
        followUps.forEach { followUp ->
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

    /** What runs after [decision], which emits through [emitter]. */
    context(handling: Handling)
    suspend fun after(
        decision: Decision<*>,
        emitter: Emitter,
        report: Report? = null,
    ) = withContext(
        emitter +
            (handling.pin ?: EmptyCoroutineContext) + (report ?: EmptyCoroutineContext),
    ) {
        decision.runFollowUps(report)
        val event = decision.outcome.event
        afters
            .filter { it.takes(event) && (decision.outcome is Outcome.Allowed || Param.Outcome in it.params) }
            .forEach { plan ->
                @Suppress("UNCHECKED_CAST")
                plan as AfterHandler<Event>
                context(handling.decided(event, decision.outcome)) { plan.runs() }.forEach { run ->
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

    /**
     * Every run of this plan for the event: one per subject (the event's own, or each queried identity for an event without
     * one), and per subject one per combination of resolved parameters.
     */
    context(handling: Handling)
    private fun HandlerPlan<*>.runs(): List<Run> {
        val shape = shapes[handling.event::class]
        val layout = bindings.availableLayout(this, shape)
        if (layout == null) {
            handling.evidence.record(EvidenceStep.Skipped, EvidenceReasons.NOT_AVAILABLE_HERE, this)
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
                handling.evidence.record(EvidenceStep.Skipped, EvidenceReasons.NOBODY_HERE, this)
                emptyList()
            }.flatMap { runsIn(it) }
    }

    /** One run per combination of resolved parameters for the subject of [binding], none when a required one is missing. */
    context(handling: Handling)
    private fun HandlerPlan<*>.runsIn(binding: EventBindings.BindingContext): List<Run> {
        val subject = binding.subject
        val selections = candidates()
        if (selections.isEmpty()) {
            handling.evidence.record(EvidenceStep.Skipped, EvidenceReasons.NO_ENTRY, this, subject = subject)
        }
        val combinations =
            selections
                .map { selected ->
                    params.mapIndexed { index, param ->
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
                                param.resolve()
                            }
                        }
                    }
                }.filter { values ->
                    val missing =
                        params.zip(values).firstOrNull { (param, value) ->
                            param !is Param.Identity && param !is Param.Value && !param.optional && value == null
                        }
                    if (missing != null) {
                        handling.evidence.record(
                            EvidenceStep.Skipped,
                            missing.first.whenMissing,
                            this,
                            entryOf(values) ?: handling.evidence.what.entry,
                            subject,
                        )
                    }
                    missing == null
                }
        return combinations.map { values ->
            Run(this, values, binding, handling) {
                params.zip(values).firstNotNullOfOrNull { (param, value) -> param.blocks(value, subject) }
            }
        }
    }

    context(handling: Handling)
    private fun HandlerPlan<*>.candidates(): List<Map<Int, PublishedEntry<*>?>> {
        val event = handling.event
        val value = event.valueKeys()
        return candidateCombinations { param ->
            val about = if (param.ofEvent) event::class else null
            handling.published
                .entries(param.entry, about)
                .filter { param.matches(it, event) }
                .filter { value == null || value.names(it.id, param) }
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

    /** The keys of the stored or live value a lifecycle event is about, or null for any other event. */
    private fun Event.valueKeys(): ValueKeys? {
        val value =
            when (this) {
                is Added<*> -> this.value
                is Changed<*> -> new
                is Removed<*> -> this.value
                else -> return null
            }
        val declaration = ((this as SubscribedEvent<*>).subscription as StoredSubscription).declaration
        return when (value) {
            is Live -> {
                valueParts.live
                    .firstOrNull { it.declaration == declaration }
                    ?.let { ValueKeys.of(it, value) }
            }

            is Stored -> {
                valueParts.stored
                    .firstOrNull { (it.declaration as Declaration.Declared).type == declaration }
                    ?.let { ValueKeys.of(it, value) }
            }

            else -> {
                null
            }
        }
    }

    /** Why [value] for this parameter keeps the rule from running for [subject] now, or null when it does not. */
    context(handling: Handling)
    private suspend fun Param.blocks(
        value: Any?,
        subject: Identity?,
    ): String? =
        when {
            this is Param.Candidate && value is Candidate<*> -> {
                val current = (if (handling.pin == null) content else handling.published).entry(value.resource)
                val published =
                    current != null && entry.isInstance(current.entry) &&
                        matches(current, handling.event)
                if (published) bookBlocks(current.id, subject) else EvidenceReasons.ENTRY_NOT_PUBLISHED
            }

            this is Param.Triggered && value is Triggered<*> -> {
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

    context(handling: Handling)
    private fun Param.resolve(): Any? =
        when (this) {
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
                valueFor(handling.event, handling.published)
            }

            is Param.Candidate -> {
                error("Candidates resolve as runs.")
            }
        }

    private companion object {
        /** The priority of a handler's verdict when no entry gave it: below every entry. */
        const val EXTENSION_PRIORITY = Int.MIN_VALUE

        /** Rules log under the runtime's name. */
        val log: Logger = Logger.getLogger(EventRuntime::class.java.name)
    }
}
