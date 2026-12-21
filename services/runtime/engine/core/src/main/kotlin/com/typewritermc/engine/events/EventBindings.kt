package com.typewritermc.engine.events

import com.typewritermc.events.BoundRuleInputs
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.Param
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.ruleType
import com.typewritermc.events.suppliesRuleInput
import com.typewritermc.stored.StoredReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import java.util.concurrent.ConcurrentHashMap
import kotlin.reflect.KClass

/** The same typed binding plan projects source demand and resolves an actual invocation. */
internal class EventBindings(providers: List<RuleProvider>) {
    private val registry = RuleBindings(providers)
    private val layouts = ConcurrentHashMap<Pair<HandlerPlan<*>, EventShape<*>?>, Layout>()

    fun layout(plan: HandlerPlan<*>, shape: EventShape<*>?): Layout = layouts.getOrPut(plan to shape) {
        val selected = plan.params.mapIndexedNotNull { index, param ->
            when (param) {
                is Param.Identity -> index to RuleInput(param.role ?: "identity$index", param.type.ruleType(param.optional))
                is Param.Value -> index to RuleInput(param.name, param.type)
                else -> null
            }
        }
        val eventSlots = shape?.identityTypes.orEmpty().map { (role, type) -> RuleSlot(role, type.ruleType()) } +
            listOf(RuleSlot(ENGINE, Engine::class.ruleType()), StoredReads.slot) +
            listOfNotNull(shape?.event?.let { RuleSlot(OCCURRENCE, it.ruleType()) })
        val unresolved = selected.map { it.second }.filter { input -> eventSlots.none { it.type.suppliesRuleInput(input.type) } }
        val leaves = registry.externalInputs(unresolved).filter { input -> eventSlots.none { it.type.suppliesRuleInput(input.type) } }
        val free = leaves.filter { (it.type.classifier as? KClass<*>)?.let { type -> Identity::class.java.isAssignableFrom(type.java) } == true }
            .groupBy { it.type.classifier as KClass<*> }.map { (type, requirements) ->
                FreeIdentity("free${type.qualifiedName}", type, requirements.any { !it.optional })
            }
        val slots = eventSlots + free.map { RuleSlot(it.name, it.type.ruleType(), distance = 1) }
        val explicit = selected.mapNotNull { (index, input) -> (plan.params[index] as? Param.Identity)?.role?.let { input.name to it } }.toMap()
        Layout(selected.map { it.first }, registry.link(selected.map { it.second }, slots, explicit), free, shape)
    }

    internal class Layout(
        val indices: List<Int>,
        val bound: BoundRuleInputs,
        private val free: List<FreeIdentity>,
        private val shape: EventShape<*>?,
    ) {
        fun contexts(subject: Identity?, held: Set<Identity>, engine: Engine, stored: StoredReads, occurrence: Any? = null, fields: Map<String, Identity>? = null): List<BindingContext> {
            var combinations = listOf(emptyMap<String, Any?>())
            for (identity in free) {
                val candidates = when {
                    identity.type.isInstance(subject) -> listOf(subject)
                    identity.required -> held.filter(identity.type::isInstance)
                    else -> listOf(null)
                }
                combinations = combinations.flatMap { prefix -> candidates.map { prefix + (identity.name to it) } }
            }
            return combinations.map { combination ->
                val values = combination.toMutableMap()
                values[ENGINE] = engine
                values[StoredReads.slot.name] = stored
                if (occurrence != null) values[OCCURRENCE] = occurrence
                if (fields != null) {
                    shape?.identityTypes?.keys?.forEach { values[it] = fields[it] }
                } else if (subject != null && shape?.identityTypes?.size == 1) {
                    values[shape.identityTypes.keys.single()] = subject
                }
                val selected = subject ?: free.firstOrNull { it.required }?.let { values[it.name] as? Identity }
                BindingContext(this, selected, values)
            }
        }
    }

    internal class BindingContext(val layout: Layout, val subject: Identity?, val values: Map<String, Any?>) {
        fun possible(): Boolean = layout.bound.possible(values)
        suspend fun resolve(): List<Any?>? = layout.bound.resolve(values)
    }

    internal data class FreeIdentity(val name: String, val type: KClass<*>, val required: Boolean)

    companion object {
        private const val ENGINE = "engine"
        private const val OCCURRENCE = "occurrence"
    }
}
