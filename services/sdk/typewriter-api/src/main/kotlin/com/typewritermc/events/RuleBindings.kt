package com.typewritermc.events

import com.typewritermc.failures.rethrowExceptional
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.yield
import kotlin.reflect.KClass
import kotlin.reflect.KType
import kotlin.reflect.KTypeProjection
import kotlin.reflect.full.createType
import kotlin.reflect.full.isSubtypeOf
import kotlin.reflect.full.starProjectedType
import kotlin.reflect.full.withNullability

/** A value supplied by an invocation. A lower distance denotes a nearer lexical scope. */
data class RuleSlot(
    val name: String,
    val type: KType,
    val distance: Int = 0,
    val effectful: Boolean = false,
)

/**
 * An explicit boundary through which external information enters rule resolution. Implementing this interface
 * registers an engine part. Resolution may suspend for availability and must preserve cancellation.
 */
interface RuleProvider : EnginePart {
    val id: String
    val inputs: List<RuleInput>
    val result: KType

    /** Whether the answer grants effects and therefore cannot be an input of a pure rule. */
    val effectful: Boolean get() = false

    /** Computed rule bodies cannot acquire effect capabilities through otherwise effectful consumers. */
    val pureInputs: Boolean get() = false

    /**
     * Independently mutable information, or null for a pure mapping over supplied values and tracked readers.
     * Keep this StateFlow object stable for the provider's lifetime. Pending means no coherent snapshot is
     * available, including disconnection. Every Ready token must be unique across state changes and restarts.
     * Publish data and token atomically, or publish Pending before changing data and Ready afterwards.
     */
    val state: StateFlow<RuleAnswer<String>>? get() = null

    /** A pure availability check. Unknown keeps a source eligible for a future occurrence. */
    fun peek(values: List<Any?>): RuleAnswer<Any?> = RuleAnswer.Pending

    /** May be retried before the caller runs. Acquire or read values here; perform the caller's effects later. */
    suspend fun resolve(values: List<Any?>): Any?
}

/** Ready includes actual null. Pending requests data and never stands for absence. */
sealed interface RuleAnswer<out T> {
    data class Ready<T>(
        val value: T,
    ) : RuleAnswer<T>

    data object Pending : RuleAnswer<Nothing>
}

/** Only mutable sources actually consulted by this attempt contribute dependency evidence. */
data class RuleResolution(
    val answer: RuleAnswer<List<Any?>?>,
    val providers: Map<String, RuleAnswer<String>>,
)

open class RuleLinkException(
    message: String,
) : IllegalArgumentException(message)

/** A required input is unavailable from the parts deployed on this host. */
class UnavailableRuleInputException(
    message: String,
) : RuleLinkException(message)

/** Links declarations before activation. Providers are considered only when direct slots cannot supply an input. */
class RuleBindings(
    providers: List<RuleProvider>,
) {
    private val providers = providers.toList()

    init {
        require(providers.map { it.id }.distinct().size == providers.size) { "Rule provider ids must be unique" }
    }

    /** Inputs introduced by provider paths, used by a lifetime policy to establish its binding population. */
    fun externalInputs(inputs: List<RuleInput>): List<RuleInput> {
        fun leaves(
            input: RuleInput,
            path: Set<String>,
        ): List<RuleInput> {
            val matching = providers.filter { it.result.supplies(input.type) }
            if (matching.isEmpty()) return listOf(input)
            return matching.flatMap { provider ->
                if (provider.id in path) throw RuleLinkException("Provider cycle: ${(path + provider.id).joinToString(" -> ")}")
                provider.inputs.flatMap { dependency ->
                    leaves(
                        if (input.optional) dependency.copy(type = dependency.type.withNullability(true)) else dependency,
                        path + provider.id,
                    )
                }
            }
        }
        return inputs.flatMap { leaves(it, emptySet()) }.distinct()
    }

    fun link(
        inputs: List<RuleInput>,
        slots: List<RuleSlot>,
        explicit: Map<String, String> = emptyMap(),
        pure: Boolean = false,
    ): BoundRuleInputs {
        require(slots.map { it.name }.distinct().size == slots.size) { "Direct rule slot names must be unique" }
        val linker = Linker(slots, explicit, pure)
        return BoundRuleInputs(inputs.map { linker.input(it, emptyList()) })
    }

    /** Earlier bindings become lexical slots in one dependency tree and share its coherent read set. */
    fun linkAfter(
        earlier: BoundRuleInputs,
        aliases: List<RuleSlot>,
        inputs: List<RuleInput>,
        slots: List<RuleSlot>,
        explicit: Map<String, String> = emptyMap(),
        pure: Boolean = false,
    ): BoundRuleInputs {
        require(aliases.size == earlier.inputs.size) { "Every earlier input needs a lexical slot" }
        require(slots.map { it.name }.distinct().size == slots.size) { "Direct rule slot names must be unique" }
        val bound = linkedMapOf<String, BoundInput>()
        aliases.zip(earlier.inputs).forEach { (alias, input) ->
            require(input.type.supplies(alias.type)) { "Bound slot ${alias.name} cannot narrow ${input.type} to ${alias.type}" }
            require(slots.any { it.name == alias.name && it.type.ruleKeyType() == alias.type.ruleKeyType() }) {
                "Bound slot ${alias.name} must be present in the lexical scope"
            }
            val binding = input.copy(effectful = input.effectful || alias.effectful)
            val previous = bound.putIfAbsent(alias.name, binding)
            if (previous != null && previous.source != input.source) throw RuleLinkException("Ambiguous bound slot ${alias.name}")
            if (previous != null) bound[alias.name] = previous.copy(effectful = previous.effectful || binding.effectful)
        }
        val linker = Linker(slots, explicit, pure, bound)
        return BoundRuleInputs(earlier.inputs + inputs.map { linker.input(it, emptyList()) })
    }

    private inner class Linker(
        val slots: List<RuleSlot>,
        val explicit: Map<String, String>,
        val pure: Boolean,
        val bound: Map<String, BoundInput> = emptyMap(),
    ) {
        fun input(
            input: RuleInput,
            path: List<String>,
            pure: Boolean = this.pure,
        ): BoundInput {
            val slot = direct(input)
            if (slot != null) {
                val previous = bound[slot.name]
                val effectful = slot.effectful || previous?.effectful == true
                if (pure && effectful) throw RuleLinkException("Pure rule input ${input.name} requires an effect capability")
                return BoundInput(previous?.source ?: Direct(slot.name), input.optional, input.type, effectful)
            }
            return provided(input, path, pure)
        }

        private fun direct(input: RuleInput): RuleSlot? {
            val candidates = slots.filter { it.type.supplies(input.type) }
            val explicitSlot = explicit[input.name]
            val direct =
                if (explicitSlot != null) {
                    candidates.filter { it.name == explicitSlot }.also {
                        if (it.isEmpty()) throw RuleLinkException("Input ${input.name} cannot use slot $explicitSlot")
                    }
                } else {
                    val distance = candidates.minOfOrNull { it.distance }
                    val nearest = candidates.filter { it.distance == distance }
                    nearest.filter { it.name == input.name }.ifEmpty { nearest }
                }
            if (direct.size > 1) throw RuleLinkException("Ambiguous input ${input.name}: ${direct.map { it.name }.sorted().joinToString()}")
            return direct.singleOrNull()
        }

        private fun provided(
            input: RuleInput,
            path: List<String>,
            pure: Boolean,
        ): BoundInput {
            val matching = providers.filter { it.result.supplies(input.type) }
            val linked = mutableListOf<Provided>()
            val failures = mutableListOf<RuleLinkException>()
            for (provider in matching) {
                try {
                    linked += linkProvider(provider, input, path, pure)
                } catch (failure: RuleLinkException) {
                    failures += failure
                }
            }
            if (linked.size >
                1
            ) {
                throw RuleLinkException(
                    "Ambiguous providers for ${input.name}: ${linked.map { it.provider.id }.sorted().joinToString()}",
                )
            }
            if (linked.size == 1) {
                val source = linked.single()
                return BoundInput(source, input.optional, input.type, source.provider.effectful || source.inputs.any { it.effectful })
            }
            if (failures.isNotEmpty()) throw (failures.firstOrNull { it !is UnavailableRuleInputException } ?: failures.first())
            if (input.optional) return BoundInput(Absent, optional = true, type = input.type, effectful = false)
            throw UnavailableRuleInputException("No provider or direct slot supplies ${input.name}: ${input.type}")
        }

        private fun linkProvider(
            provider: RuleProvider,
            input: RuleInput,
            path: List<String>,
            pure: Boolean,
        ): Provided {
            if (pure && provider.effectful) throw RuleLinkException("Pure rule input ${input.name} requires effect provider ${provider.id}")
            if (provider.id in path) throw RuleLinkException("Provider cycle: ${(path + provider.id).joinToString(" -> ")}")
            return Provided(provider, provider.inputs.map { input(it, path + provider.id, pure || provider.pureInputs) })
        }
    }
}

/** A validated invocation plan. Null means a required value is currently absent, so the caller does not run. */
class BoundRuleInputs internal constructor(
    internal val inputs: List<BoundInput>,
) {
    suspend fun resolve(values: Map<String, Any?>): List<Any?>? =
        when (val answer = awaitReady(values).answer) {
            is RuleAnswer.Ready -> answer.value
            RuleAnswer.Pending -> error("An awaited input resolution cannot remain pending")
        }

    /** Waits in place and retains the evidence from the exact successful attempt. */
    suspend fun awaitTracked(values: Map<String, Any?>): RuleResolution {
        val attempt = awaitReady(values)
        return RuleResolution(attempt.answer, attempt.states.providers())
    }

    private suspend fun awaitReady(values: Map<String, Any?>): ResolutionAttempt {
        while (true) {
            val attempt = attempt(values)
            when (attempt.answer) {
                is RuleAnswer.Ready -> {
                    return attempt
                }

                RuleAnswer.Pending -> {
                    yield()
                    attempt.states.awaitChange()
                }
            }
        }
    }

    /** One pinned attempt. Durable hosts release pending work instead of waiting for reconnection. */
    suspend fun resolveAnswer(values: Map<String, Any?>): RuleAnswer<List<Any?>?> = resolveTracked(values).answer

    suspend fun resolveTracked(values: Map<String, Any?>): RuleResolution {
        val attempt = attempt(values)
        return RuleResolution(attempt.answer, attempt.states.providers())
    }

    private suspend fun attempt(values: Map<String, Any?>): ResolutionAttempt {
        currentCoroutineContext().ensureActive()
        val resolution = Resolution(values)
        val resolved = runCatching { resolveInputs(inputs, resolution) }
        currentCoroutineContext().ensureActive()
        resolved.exceptionOrNull()?.rethrowExceptional()
        val answer = if (resolution.states.current()) answerOf(resolved.getOrThrow()) else RuleAnswer.Pending
        return ResolutionAttempt(answer, resolution.states)
    }

    val providerIds: Set<String> get() = providers(inputs).mapTo(linkedSetOf()) { it.id }

    /** Exact lexical inputs selected by this plan, including inputs consumed through providers. */
    val slotNames: Set<String> get() {
        fun selected(bound: List<BoundInput>): Set<String> =
            bound
                .flatMap { input ->
                    when (val source = input.source) {
                        is Direct -> setOf(source.name)
                        is Provided -> selected(source.inputs)
                        Absent -> emptySet()
                    }
                }.toSet()
        return selected(inputs)
    }

    /** A pure snapshot used to compose lexical binding stages without resolving providers. */
    fun peek(values: Map<String, Any?>): RuleAnswer<List<Any?>?> {
        val preview = Preview(values)
        val result = runCatching { partialInputs(inputs, preview) }
        result.exceptionOrNull()?.rethrowExceptional()
        return if (preview.states.current()) answerOf(result.getOrThrow()) else RuleAnswer.Pending
    }

    /** Omitted or disconnected values remain possible. Explicit null denotes known absence. */
    fun possible(values: Map<String, Any?>): Boolean =
        when (val answer = peek(values)) {
            RuleAnswer.Pending -> true
            is RuleAnswer.Ready -> answer.value != null
        }
}

internal data class BoundInput(
    val source: BoundSource,
    val optional: Boolean,
    val type: KType,
    val effectful: Boolean,
)

internal sealed interface BoundSource

private data class Direct(
    val name: String,
) : BoundSource

private data class Provided(
    val provider: RuleProvider,
    val inputs: List<BoundInput>,
) : BoundSource

private data object Absent : BoundSource

private class Resolution(
    val direct: Map<String, Any?>,
) {
    val provided = mutableMapOf<Provided, Any?>()
    val states = ProviderReadState()
}

private class Preview(
    val direct: Map<String, Any?>,
) {
    val states = ProviderReadState()
}

private data class ResolutionAttempt(
    val answer: RuleAnswer<List<Any?>?>,
    val states: ProviderReadState,
)

/** A coherent read set for external boundaries, shared by suspended resolution and source snapshots. */
private class ProviderReadState {
    private val observed = linkedMapOf<StateFlow<RuleAnswer<String>>, RuleAnswer<String>>()
    private val consulted = linkedMapOf<String, RuleAnswer<String>>()

    fun available(provider: RuleProvider): Boolean {
        val state = provider.state ?: return current()
        val snapshot = state.value
        observed.putIfAbsent(state, snapshot)
        consulted.putIfAbsent(provider.id, snapshot)
        return snapshot is RuleAnswer.Ready && current()
    }

    fun providers(): Map<String, RuleAnswer<String>> = consulted.toMap()

    fun current(): Boolean = observed.all { (state, snapshot) -> state.value == snapshot }

    suspend fun awaitChange() {
        val snapshots = observed.entries.map { it.key to it.value }
        when (snapshots.size) {
            0 -> {
                yield()
            }

            1 -> {
                snapshots.single().let { (state, snapshot) -> state.first { it != snapshot } }
            }

            else -> {
                combine(snapshots.map { it.first }) { values ->
                    values.indices.any { values[it] != snapshots[it].second }
                }.first { it }
            }
        }
    }

    suspend fun resolve(block: suspend () -> Any?): Any? {
        if (!current()) return UnknownInput
        if (observed.isEmpty()) return block()
        return coroutineScope {
            val answer = async(start = CoroutineStart.UNDISPATCHED) { block() }
            if (answer.isCompleted) return@coroutineScope if (current()) answer.await() else UnknownInput
            val changed = async(start = CoroutineStart.UNDISPATCHED) { awaitChange() }
            try {
                select {
                    answer.onJoin { if (current()) answer.await() else UnknownInput }
                    changed.onAwait { UnknownInput }
                }
            } finally {
                answer.cancel()
                changed.cancel()
            }
        }
    }
}

private suspend fun resolveInputs(
    inputs: List<BoundInput>,
    resolution: Resolution,
): List<Any?>? {
    val values = ArrayList<Any?>(inputs.size)
    for (input in inputs) {
        val value =
            when (val source = input.source) {
                is Direct -> resolution.direct[source.name]
                is Provided -> resolveProvided(source, resolution)
                Absent -> null
            }
        if (value == null && !input.optional) return null
        values += value
    }
    return values
}

private suspend fun resolveProvided(
    source: Provided,
    resolution: Resolution,
): Any? {
    if (resolution.provided.containsKey(source)) return resolution.provided[source]
    val arguments = resolveInputs(source.inputs, resolution)
    val result =
        when {
            arguments == null -> null
            arguments.any { it === UnknownInput } -> UnknownInput
            !resolution.states.available(source.provider) -> UnknownInput
            else -> resolution.states.resolve { source.provider.resolve(arguments) }
        }
    resolution.provided[source] = result
    return result
}

private fun KType.supplies(required: KType): Boolean = withNullability(false).isSubtypeOf(required.withNullability(false))

private fun providers(inputs: List<BoundInput>): List<RuleProvider> =
    inputs.flatMap {
        val source = it.source
        if (source is Provided) listOf(source.provider) + providers(source.inputs) else emptyList()
    }

private data object UnknownInput

private fun answerOf(values: List<Any?>?): RuleAnswer<List<Any?>?> =
    if (values?.any { it === UnknownInput } == true) RuleAnswer.Pending else RuleAnswer.Ready(values)

private fun partialInputs(
    inputs: List<BoundInput>,
    preview: Preview,
): List<Any?>? {
    val result = ArrayList<Any?>(inputs.size)
    for (input in inputs) {
        val value = partialValue(input.source, preview)
        if (value == null && !input.optional) return null
        result += value
    }
    return result
}

private fun partialValue(
    source: BoundSource,
    preview: Preview,
): Any? =
    when (source) {
        is Direct -> {
            if (source.name in preview.direct) preview.direct[source.name] else UnknownInput
        }

        is Provided -> {
            val arguments = partialInputs(source.inputs, preview)
            when {
                arguments == null -> {
                    null
                }

                arguments.any { it === UnknownInput } -> {
                    UnknownInput
                }

                !preview.states.available(source.provider) -> {
                    UnknownInput
                }

                else -> {
                    when (val answer = source.provider.peek(arguments)) {
                        RuleAnswer.Pending -> UnknownInput
                        is RuleAnswer.Ready -> answer.value
                    }
                }
            }
        }

        Absent -> {
            null
        }
    }

/** The declaration type of a runtime slot, with generic arguments intentionally unconstrained. */
fun KClass<*>.ruleType(nullable: Boolean = false): KType = starProjectedType.withNullability(nullable)

fun KType.suppliesRuleInput(required: KType): Boolean = supplies(required)

fun KClass<*>.ruleType(arguments: List<KType>): KType = createType(arguments.map(KTypeProjection::invariant))

/** The key type of a dependency, independent of whether the caller accepts absence. */
fun KType.ruleKeyType(): KType = withNullability(false)
