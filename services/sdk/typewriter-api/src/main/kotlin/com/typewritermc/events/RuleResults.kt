package com.typewritermc.events

import com.typewritermc.live.Live
import com.typewritermc.stored.Stored
import kotlin.reflect.KClass
import kotlin.reflect.KType

/** An answer whose retained lifetime must have an explicit result policy. This marker carries no portable data. */
interface RetainedResult

/** A discovered lifetime policy. Hosts own enumeration, placement and applying or retiring answers. */
interface RuleResultPolicy : EnginePart {
    val id: String
    val host: KClass<out RuleResultHost>
    val fallback: Boolean get() = false

    fun accepts(result: KType): Boolean
}

/** A host service receives selected declarations; its registration owns their runtime resources. */
interface RuleResultHost : EnginePart {
    fun install(rules: List<MaintainedRule<*, *>>): RuleResultRegistration
}

interface StoredRuleHost : RuleResultHost

interface ComputedRuleHost : RuleResultHost

/** Works out live values from others for the keys something reads. An engine is one; its graph runs the rules. */
interface LiveRuleHost : RuleResultHost

/** Dependencies introduced by a host are ordinary providers. Closing releases the host's runtime claims and jobs. */
interface RuleResultRegistration : AutoCloseable {
    val providers: List<RuleProvider> get() = emptyList()
}

object StoredResultPolicy : RuleResultPolicy {
    override val id = "stored"
    override val host = StoredRuleHost::class

    override fun accepts(result: KType): Boolean =
        (result.classifier as? KClass<*>)?.let { Stored::class.java.isAssignableFrom(it.java) } == true
}

object LiveResultPolicy : RuleResultPolicy {
    override val id = "live"
    override val host = LiveRuleHost::class

    override fun accepts(result: KType): Boolean =
        (result.classifier as? KClass<*>)?.let { Live::class.java.isAssignableFrom(it.java) } == true
}

object ComputedResultPolicy : RuleResultPolicy {
    override val id = "computed"
    override val host = ComputedRuleHost::class
    override val fallback = true

    override fun accepts(result: KType): Boolean =
        (result.classifier as? KClass<*>)?.let { !RetainedResult::class.java.isAssignableFrom(it.java) } == true
}

/** Selects ownership before placement. Absent host capabilities leave a valid declaration to its eligible host. */
class RuleResults(
    rules: List<MaintainedRule<*, *>>,
    policies: List<RuleResultPolicy>,
) {
    private val selected: List<Selection>

    init {
        require(policies.map { it.id }.distinct().size == policies.size) { "Rule result policy ids must be unique" }
        require(rules.map { it.id }.distinct().size == rules.size) { "Maintained rule ids must be unique" }
        selected =
            rules.map { rule ->
                val matching = policies.filter { it.accepts(rule.result) }
                val candidates = matching.filterNot { it.fallback }.ifEmpty { matching }
                if (candidates.isEmpty()) throw RuleLinkException("No result policy owns ${rule.id}: ${rule.result}")
                if (candidates.size >
                    1
                ) {
                    throw RuleLinkException("Ambiguous result policies for ${rule.id}: ${candidates.map { it.id }.sorted().joinToString()}")
                }
                Selection(rule, candidates.single())
            }
    }

    /** Lets an existing lifecycle service consume its selected declarations without adopting another runner. */
    fun forHost(host: KClass<out RuleResultHost>): List<MaintainedRule<*, *>> = selected.filter { it.policy.host == host }.map { it.rule }

    fun install(hosts: List<RuleResultHost>): RuleResultRegistration {
        val registrations = mutableListOf<RuleResultRegistration>()
        return runCatching {
            selected.groupBy { it.policy.host }.forEach { (type, declarations) ->
                val available = hosts.filter(type::isInstance)
                require(available.size <= 1) { "Multiple rule result hosts supply ${type.qualifiedName}" }
                available.singleOrNull()?.let { host -> registrations += host.install(declarations.map { it.rule }) }
            }
            object : RuleResultRegistration {
                override val providers = registrations.flatMap { it.providers }

                override fun close() {
                    closeRegistrations(registrations)
                }
            }
        }.onFailure { closeRegistrations(registrations, it) }.getOrThrow()
    }

    private data class Selection(
        val rule: MaintainedRule<*, *>,
        val policy: RuleResultPolicy,
    )
}

/** Ephemeral values borrow the consumer's tracked receiver and readers; they own no independent schedule. */
class ComputedRules : ComputedRuleHost {
    override fun install(rules: List<MaintainedRule<*, *>>): RuleResultRegistration =
        object : RuleResultRegistration {
            override val providers = rules.map(::computedRuleProvider)

            override fun close() = Unit
        }
}

private fun computedRuleProvider(raw: MaintainedRule<*, *>): RuleProvider {
    @Suppress("UNCHECKED_CAST")
    val rule = raw as MaintainedRule<Any, Any>
    return object : RuleProvider {
        override val id = "computed:${rule.id}"
        override val inputs = listOf(RuleInput("receiver", rule.receiver)) + rule.inputs
        override val result = rule.result
        override val pureInputs = true

        override suspend fun resolve(values: List<Any?>): Any? = rule.run(requireNotNull(values.first()), values.drop(1))
    }
}

private fun closeRegistrations(
    registrations: List<RuleResultRegistration>,
    original: Throwable? = null,
) {
    val failures = registrations.asReversed().mapNotNull { registration -> runCatching { registration.close() }.exceptionOrNull() }
    val first = original ?: failures.firstOrNull() ?: return
    failures.filter { it !== first }.forEach(first::addSuppressed)
    if (original == null) throw first
}
