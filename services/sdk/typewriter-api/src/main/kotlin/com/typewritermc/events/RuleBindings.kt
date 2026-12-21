package com.typewritermc.events

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlin.reflect.KClass
import kotlin.reflect.KType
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
    val effectful: Boolean get() = false
    val changes: Flow<Unit> get() = emptyFlow()

    /** A pure availability check. Unknown keeps a source eligible for a future occurrence. */
    fun peek(values: List<Any?>): RuleAnswer<Any?> = RuleAnswer.Pending

    suspend fun resolve(values: List<Any?>): Any?
}

/** Ready includes actual null. Pending requests data and never stands for absence. */
sealed interface RuleAnswer<out T> {
    data class Ready<T>(val value: T) : RuleAnswer<T>
    data object Pending : RuleAnswer<Nothing>
}

class RuleLinkException(
    message: String,
) : IllegalArgumentException(message)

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

    private inner class Linker(
        val slots: List<RuleSlot>,
        val explicit: Map<String, String>,
        val pure: Boolean,
    ) {
        fun input(
            input: RuleInput,
            path: List<String>,
        ): BoundInput {
            val candidates = slots.filter { it.type.supplies(input.type) }
            val explicitSlot = explicit[input.name]
            val direct = if (explicitSlot != null) {
                candidates.filter { it.name == explicitSlot }.also {
                    if (it.isEmpty()) throw RuleLinkException("Input ${input.name} cannot use slot $explicitSlot")
                }
            } else {
                val distance = candidates.minOfOrNull { it.distance }
                val nearest = candidates.filter { it.distance == distance }
                nearest.filter { it.name == input.name }.ifEmpty { nearest }
            }
            if (direct.size > 1) throw RuleLinkException("Ambiguous input ${input.name}: ${direct.map { it.name }.sorted().joinToString()}")
            if (direct.size == 1) {
                val slot = direct.single()
                if (pure && slot.effectful) throw RuleLinkException("Pure rule input ${input.name} requires an effect capability")
                return BoundInput(Direct(slot.name), input.optional)
            }
            val matching = providers.filter { it.result.supplies(input.type) }
            val linked = mutableListOf<Provided>()
            val failures = mutableListOf<RuleLinkException>()
            for (provider in matching) {
                try {
                    if (pure &&
                        provider.effectful
                    ) {
                        throw RuleLinkException("Pure rule input ${input.name} requires effect provider ${provider.id}")
                    }
                    if (provider.id in path) throw RuleLinkException("Provider cycle: ${(path + provider.id).joinToString(" -> ")}")
                    linked += Provided(provider, provider.inputs.map { input(it, path + provider.id) })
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
            if (linked.size == 1) return BoundInput(linked.single(), input.optional)
            if (failures.isNotEmpty()) throw failures.first()
            if (input.optional) return BoundInput(Absent, optional = true)
            throw RuleLinkException("No provider or direct slot supplies ${input.name}: ${input.type}")
        }
    }
}

/** A validated invocation plan. Null means a required value is currently absent, so the caller does not run. */
class BoundRuleInputs internal constructor(
    private val inputs: List<BoundInput>,
) {
    suspend fun resolve(values: Map<String, Any?>): List<Any?>? = resolveInputs(inputs, Resolution(values))

    val providerIds: Set<String> get() = providers(inputs).mapTo(linkedSetOf()) { it.id }

    /** Omitted values belong to a future occurrence. Explicit null denotes known absence. */
    fun possible(values: Map<String, Any?>): Boolean = partialInputs(inputs, values) != null
}

internal data class BoundInput(
    val source: BoundSource,
    val optional: Boolean,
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
}

private suspend fun resolveInputs(
    inputs: List<BoundInput>,
    resolution: Resolution,
): List<Any?>? {
    val values = ArrayList<Any?>(inputs.size)
    for (input in inputs) {
        val value =
            when (val source = input.source) {
                is Direct -> {
                    resolution.direct[source.name]
                }

                is Provided -> {
                    if (resolution.provided.containsKey(source)) {
                        resolution.provided[source]
                    } else {
                        val arguments = resolveInputs(source.inputs, resolution)
                        val result = if (arguments == null) null else source.provider.resolve(arguments)
                        resolution.provided[source] = result
                        result
                    }
                }

                Absent -> {
                    null
                }
            }
        if (value == null && !input.optional) return null
        values += value
    }
    return values
}

private fun KType.supplies(required: KType): Boolean = withNullability(false).isSubtypeOf(required.withNullability(false))

private fun providers(inputs: List<BoundInput>): List<RuleProvider> =
    inputs.flatMap {
        val source = it.source
        if (source is Provided) listOf(source.provider) + providers(source.inputs) else emptyList()
    }

private data object UnknownInput

private fun partialInputs(
    inputs: List<BoundInput>,
    values: Map<String, Any?>,
): List<Any?>? {
    val result = ArrayList<Any?>(inputs.size)
    for (input in inputs) {
        val value =
            when (val source = input.source) {
                is Direct -> {
                    if (source.name in values) values[source.name] else UnknownInput
                }

                is Provided -> {
                    val arguments = partialInputs(source.inputs, values)
                    when {
                        arguments == null -> null
                        arguments.any { it === UnknownInput } -> UnknownInput
                        else -> when (val answer = source.provider.peek(arguments)) {
                            RuleAnswer.Pending -> UnknownInput
                            is RuleAnswer.Ready -> answer.value
                        }
                    }
                }

                Absent -> {
                    null
                }
            }
        if (value == null && !input.optional) return null
        result += value
    }
    return result
}

/** The declaration type of a runtime slot, with generic arguments intentionally unconstrained. */
fun KClass<*>.ruleType(nullable: Boolean = false): KType = starProjectedType.withNullability(nullable)

fun KType.suppliesRuleInput(required: KType): Boolean = supplies(required)
