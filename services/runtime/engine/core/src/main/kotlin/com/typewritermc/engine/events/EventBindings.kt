package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.events.BoundRuleInputs
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleLinkException
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.RuleUse
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.UnavailableRuleInputException
import com.typewritermc.events.Values
import com.typewritermc.events.ruleKeyType
import com.typewritermc.events.ruleType
import com.typewritermc.events.suppliesRuleInput
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.live.LiveReads
import com.typewritermc.stored.StoredReads
import kotlinx.coroutines.flow.StateFlow
import java.util.concurrent.ConcurrentHashMap
import kotlin.reflect.KClass
import kotlin.reflect.KType

/** The same typed binding plan projects source demand and resolves an actual invocation. */
internal class EventBindings(
    providers: List<RuleProvider>,
) {
    private val registry = RuleBindings(providers)
    private val providerStates = providers.mapNotNull { provider -> provider.state?.let { provider.id to it } }.toMap()
    private val layouts = ConcurrentHashMap<Pair<HandlerPlan<*>, EventShape<*>?>, Layout>()

    private val unavailable = ConcurrentHashMap.newKeySet<Pair<HandlerPlan<*>, EventShape<*>?>>()

    /** A shared declaration can be runnable on a host supplying its required capabilities. */
    fun availableLayout(
        plan: HandlerPlan<*>,
        shape: EventShape<*>?,
    ): Layout? {
        val key = plan to shape
        if (key in unavailable) return null
        try {
            return layout(plan, shape)
        } catch (_: UnavailableRuleInputException) {
            unavailable += key
            return null
        }
    }

    fun layout(
        plan: HandlerPlan<*>,
        shape: EventShape<*>?,
    ): Layout =
        layouts.getOrPut(plan to shape) {
            val selected = requirements(plan)
            val use = if (plan is LiveWriter<*>) RuleUse.Sample else RuleUse.Handler
            val scopes = scopedInputs(plan)
            val eventSlots = occurrenceSlots(shape, scopes)
            val identityInputs = selected.filter { plan.params[it.first] is Param.Identity }
            val valueInputs = selected.filter { plan.params[it.first] is Param.Value }
            val explicit =
                identityInputs
                    .mapNotNull { (index, input) ->
                        (plan.params[index] as Param.Identity).role?.let { input.name to it }
                    }.toMap()
            val identityPopulation = population(identityInputs.map { it.second }, eventSlots)
            val identitySlots = eventSlots + identityPopulation.map { it.slot }
            val identities = registry.link(identityInputs.map { it.second }, identitySlots, explicit, use)
            val aliases = identityInputs.map { (_, input) -> RuleSlot(input.name, input.type.ruleKeyType(), distance = -1) }
            val valueSlots = aliases.distinct() + identitySlots.filter { outer -> aliases.none { it.name == outer.name } }
            val valuePopulation = population(valueInputs.map { it.second }, valueSlots)
            val allSlots = valueSlots + valuePopulation.map { it.slot }
            val bound = registry.linkAfter(identities, aliases, valueInputs.map { it.second }, allSlots, use = use)
            if (plan is LiveWriter<*> && bound.slotNames.any { it == LiveReads.slot.name || it == StoredReads.slot.name }) {
                throw RuleLinkException(
                    "The live writer ${plan::class.simpleName} reads a live or stored value, which it would not be told changed. " +
                        "Work one value out from others in a derive.",
                )
            }
            Layout(
                identityInputs.map { it.first } + valueInputs.map { it.first },
                bound,
                identityPopulation + valuePopulation,
                shape,
                scopes,
                providerStates,
            )
        }

    private fun requirements(plan: HandlerPlan<*>): List<Pair<Int, RuleInput>> =
        plan.params.mapIndexedNotNull { index, param ->
            when (param) {
                is Param.Identity -> index to RuleInput(param.role ?: "identity$index", param.type)
                is Param.Value -> index to RuleInput(param.name, param.type)
                else -> null
            }
        }

    private fun scopedInputs(plan: HandlerPlan<*>): List<ScopedInput> =
        plan.params.mapIndexedNotNull { index, param ->
            when (param) {
                is Param.Candidate -> {
                    ScopedInput(
                        index,
                        param.name ?: "candidate$index",
                        "${param.name ?: "candidate$index"}.resource",
                        Candidate::class.ruleType(listOf(param.entryType)),
                        ResourceIdentity::class.ruleType(listOf(param.entryType)),
                    )
                }

                is Param.Triggered -> {
                    ScopedInput(
                        index,
                        "receiver",
                        "resource",
                        Triggered::class.ruleType(listOf(param.entryType)),
                        ResourceIdentity::class.ruleType(listOf(param.entryType)),
                    )
                }

                else -> {
                    null
                }
            }
        }

    private fun occurrenceSlots(
        shape: EventShape<*>?,
        scopes: List<ScopedInput>,
    ): List<RuleSlot> {
        val scopedSlots = scopes.flatMap { listOf(RuleSlot(it.name, it.type), RuleSlot(it.resourceName, it.resourceType)) }
        return scopedSlots +
            shape
                ?.identityTypes
                .orEmpty()
                .filterKeys { name -> scopedSlots.none { it.name == name } }
                .map { (role, type) -> RuleSlot(role, type, distance = 1) } +
            listOf(RuleSlot(ENGINE, Engine::class.ruleType(), distance = 2), *RunReads.slots) +
            listOfNotNull(shape?.event?.let { RuleSlot(OCCURRENCE, it.ruleType(), distance = 1) }) +
            listOfNotNull(
                shape?.subjectType?.takeIf { "subject" !in shape.identityTypes }?.let { RuleSlot("subject", it.ruleType(), distance = 2) },
            )
    }

    private fun population(
        inputs: List<RuleInput>,
        slots: List<RuleSlot>,
    ): List<FreeIdentity> {
        val unresolved = inputs.filter { input -> slots.none { it.type.suppliesRuleInput(input.type) } }
        return registry
            .externalInputs(unresolved)
            .filter { input -> slots.none { it.type.suppliesRuleInput(input.type) } }
            .filter { (it.type.classifier as? KClass<*>)?.let { type -> Identity::class.java.isAssignableFrom(type.java) } == true }
            .groupBy { it.name to it.type.ruleKeyType() }
            .map { (key, requirements) -> FreeIdentity(key.first, key.second, requirements.any { !it.optional }) }
    }

    internal class Layout(
        val indices: List<Int>,
        private val bound: BoundRuleInputs,
        private val free: List<FreeIdentity>,
        private val shape: EventShape<*>?,
        private val scopes: List<ScopedInput>,
        private val providerStates: Map<String, StateFlow<RuleAnswer<String>>>,
    ) {
        val providerIds: Set<String> get() = bound.providerIds

        fun possible(values: Map<String, Any?>): Boolean = bound.possible(values)

        /** The inputs as far as they are known now, without waiting for any. */
        fun peek(values: Map<String, Any?>): RuleAnswer<List<Any?>?> = bound.peek(values)

        suspend fun resolve(values: Map<String, Any?>): List<Any?>? {
            val resolution = bound.awaitTracked(values)
            if (resolution.providers.isNotEmpty()) {
                EngineGraph.validateInputs {
                    resolution.providers.all { (provider, snapshot) -> providerStates[provider]?.value == snapshot }
                }
            }
            return when (val answer = resolution.answer) {
                is RuleAnswer.Ready -> answer.value
                RuleAnswer.Pending -> error("An awaited input resolution cannot remain pending")
            }
        }

        fun scopeValues(values: List<Any?>): Map<String, Any?> =
            buildMap {
                scopes.forEach { slot ->
                    val value = values[slot.index] as? Values<*>
                    put(slot.name, value)
                    put(slot.resourceName, value?.resource)
                }
            }

        fun addresses(entries: Map<Int, PublishedEntry<*>?>): Map<String, Any?> =
            buildMap {
                scopes.forEach { slot ->
                    if (slot.index in entries) {
                        val entry = entries[slot.index]
                        put(slot.resourceName, entry?.id)
                        if (entry == null) put(slot.name, null)
                    }
                }
            }

        /** Whether a run about [subject] needs somebody else who is here, so it depends on who that is. */
        fun asksWhoIsHere(subject: Identity?): Boolean = free.any { it.required && !it.accepts(subject) }

        fun contexts(
            subject: Identity?,
            held: Set<Identity>,
            engine: Engine,
            reads: RunReads,
            occurrence: Any? = null,
            fields: Map<String, Identity>? = null,
        ): List<BindingContext> =
            combinations(subject, held).map { combination ->
                val values = combination.toMutableMap()
                values[ENGINE] = engine
                if (shape?.subjectType != null && "subject" !in shape.identityTypes) values["subject"] = subject
                values += reads.slots
                if (occurrence != null) values[OCCURRENCE] = occurrence
                if (fields != null) {
                    shape?.identityTypes?.keys?.forEach { values[it] = fields[it] }
                } else if (subject != null && shape?.identityTypes?.size == 1) {
                    values[shape.identityTypes.keys.single()] = subject
                }
                // Whose books count is up to a player among them, also when the event is about something else.
                val about = listOf(subject) + free.filter { it.required }.map { values[it.name] as? Identity }
                val selected = about.firstOrNull { it is Protagonist || it is Session } ?: about.firstNotNullOfOrNull { it }
                BindingContext(this, selected, values)
            }

        private fun combinations(
            subject: Identity?,
            held: Set<Identity>,
        ): List<Map<String, Any?>> {
            var combinations = listOf(emptyMap<String, Any?>())
            for (identity in free) {
                val candidates =
                    when {
                        identity.accepts(subject) -> listOf(subject)
                        identity.required -> held.filter(identity::accepts)
                        else -> listOf(null)
                    }
                combinations = combinations.flatMap { prefix -> candidates.map { prefix + (identity.name to it) } }
            }
            return combinations
        }
    }

    internal class BindingContext(
        val layout: Layout,
        val subject: Identity?,
        val values: Map<String, Any?>,
    ) {
        fun possible(extra: Map<String, Any?> = emptyMap()): Boolean = layout.possible(values + extra)

        suspend fun resolve(extra: Map<String, Any?> = emptyMap()): List<Any?>? = layout.resolve(values + extra)
    }

    internal data class ScopedInput(
        val index: Int,
        val name: String,
        val resourceName: String,
        val type: kotlin.reflect.KType,
        val resourceType: kotlin.reflect.KType,
    )

    internal data class FreeIdentity(
        val name: String,
        val type: KType,
        val required: Boolean,
    ) {
        val slot: RuleSlot get() = RuleSlot(name, type, distance = 1)

        fun accepts(value: Any?): Boolean = (type.classifier as KClass<*>).isInstance(value)
    }

    companion object {
        private const val ENGINE = "engine"
        private const val OCCURRENCE = "occurrence"
    }
}

/** The subscription [event] was raised for, an entry as [content] has it now, when it is of the kind this parameter asks. */
internal fun Param.Subscription.valueFor(
    event: Event,
    content: EngineContent,
): Any? {
    if (event !is SubscribedEvent<*>) return null
    val resource = event.resource
    val subscription = if (resource == null) event.subscription else content.entry(resource)?.entry
    return subscription?.takeIf(type::isInstance)
}

/** Every subscription of an event that is asked for this way, by what an [EventKey] knows it by. */
internal fun HandlerSubscription?.subscriptions(published: (KClass<out Entry>) -> List<PublishedEntry<*>>): Map<Any, Any> =
    when (this) {
        null -> mapOf(Unit to Unit)
        is HandlerSubscription.Object -> mapOf(instance to instance)
        is HandlerSubscription.Entries -> published(type).associate { it.id to it.entry }
    }

/** An event for an entry that does not say which one would be for none, so whoever raises it hears that at once. */
internal fun <E : Event> E.namingItsEntry(): E {
    require((this as? SubscribedEvent<*>)?.subscription !is Entry || resource != null) {
        "${this::class.simpleName} is raised for a published entry without naming it. Override `resource` in the event, and " +
            "pass the `resource` of the key it is raised for."
    }
    return this
}

/** Whether this handler takes [event]: its class, its subscription, and for a step handler the entry it fired into. */
internal fun HandlerPlan<*>.takes(event: Event): Boolean {
    if (!this.event.isInstance(event)) return false
    val selected = (event as? SubscribedEvent<*>)?.subscription
    val wanted = subscription
    if (wanted != null && !wanted.type.isInstance(selected)) return false
    if (wanted is HandlerSubscription.Object && wanted.instance != selected) return false
    val entry = entry ?: return true
    return event is TriggeredEvent<*> && entry.isInstance(event.entry)
}

/** Candidate enumeration is shared by source projection and occurrence dispatch. */
internal fun HandlerPlan<*>.candidateCombinations(find: (Param.Candidate) -> List<PublishedEntry<*>>): List<Map<Int, PublishedEntry<*>?>> {
    var result = listOf(emptyMap<Int, PublishedEntry<*>?>())
    params.forEachIndexed { index, param ->
        if (param is Param.Candidate) {
            val found = find(param)
            val options: List<PublishedEntry<*>?> = if (found.isEmpty() && param.optional) listOf(null) else found
            result = result.flatMap { prefix -> options.map { prefix + (index to it) } }
        }
    }
    return result
}

/** Where one run reads stored and live values from. Asking which handlers could run reads no live value. */
internal class RunReads(
    stored: StoredReads,
    live: LiveReads = LiveReads.Unasked,
) {
    /** What fills [RunReads.Companion.slots], by slot name. */
    val slots: Map<String, Any> = mapOf(StoredReads.slot.name to stored, LiveReads.slot.name to live)

    companion object {
        val slots: Array<RuleSlot> = arrayOf(StoredReads.slot, LiveReads.slot)
    }
}
