package com.typewritermc.realm.storage

import com.typewritermc.events.EngineParts
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.RuleUse
import com.typewritermc.events.StoredHandler
import com.typewritermc.identity.Identity
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredReads
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.storedRuleProviders
import com.typewritermc.stored.transition
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.type_catalog.DataValue

/** A journal occurrence owns its original values. The work token and returned write commit together. */
internal class RealmStoredHandlers(
    private val codec: StoredCodec,
    parts: EngineParts,
    providers: List<RuleProvider>,
    private val providerStates: StoredProviderStates,
    private val clock: java.time.Clock,
    private val published: suspend (String) -> com.typewritermc.formula.execution.ExecutionValues?,
) : StoredWorkPolicy {
    private val shapes = parts.of(StoredShape::class)
    private val linker = RuleBindings(providers + storedRuleProviders(shapes))
    private val plans = parts.of(StoredHandler::class).map(::link).associateBy { it.id }

    override fun accepts(key: String) = key.startsWith(PREFIX)

    @Suppress("UNCHECKED_CAST")
    private fun link(raw: StoredHandler<*>): Plan {
        val handler = raw as StoredHandler<Event>
        val subscription = (handler.subscription as HandlerSubscription.Object).instance as StoredSubscription
        val shape = shapes.single { it.declaration == Declaration.Declared(subscription.declaration) } as StoredShape<Stored>
        val slots = shape.inputs.map { RuleSlot(it.name, it.type) } + StoredReads.slot + RuleSlot("row", shape.type)
        val inputs =
            handler.params.map { param ->
                when (param) {
                    is Param.Identity -> RuleInput(param.role ?: "identity", param.type)
                    is Param.Value -> RuleInput(param.name, param.type)
                    else -> error("A realm handler needs portable inputs: $param")
                }
            }
        return Plan(handler, subscription, shape, linker.link(inputs, slots, use = RuleUse.Maintained))
    }

    private data class Plan(
        val handler: StoredHandler<Event>,
        val subscription: StoredSubscription,
        val shape: StoredShape<Stored>,
        val inputs: com.typewritermc.events.BoundRuleInputs,
    ) {
        val id = handler.javaClass.name
    }

    override suspend fun changed(event: StoredInvalidation): List<StoredDependent> =
        if (plans.isEmpty()) {
            emptyList()
        } else {
            buildList {
                for ((address, after) in event.changes) {
                    val declaration =
                        StoredDeclaration.serializer.fromJsonCode(address.declaration) as? StoredDeclaration.DeclaredWrapper ?: continue
                    val owners = event.lifetimes.filterKeys(address.owners::contains)
                    if (owners.size != address.owners.size) continue
                    val matching = plans.values.filter { it.matches(declaration.value, event.before[address], after) }
                    for (plan in matching) {
                        add(StoredDependent("$PREFIX${plan.id}:${event.id}:${address.encoded}", owners, after = mapOf(address to after)))
                    }
                }
            }
        }

    private fun Plan.matches(
        declaration: String,
        old: JsonElement?,
        new: JsonElement?,
    ): Boolean = subscription.declaration == declaration && handler.event.isInstance(subscription.transition(null, old, new))

    private fun Plan.keys(row: Stored) =
        shape.keys(row).mapValues { (_, key) ->
            when (key) {
                is Owner.One -> key.identity
                is Owner.Group -> key.identities
            }
        }

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        val plan = plans[work.key.removePrefix(PREFIX).substringBefore(':')] ?: return
        val address = work.after.keys.single()

        fun record(value: JsonElement?) = value?.let { codec.record(DataValue.serializer.fromJson(it)) }
        val old = record(work.before[address])
        val new = record(work.after[address])
        val row = new ?: old ?: return
        val keys = plan.keys(row)
        val owner = keys.values.filterIsInstance<Identity>().singleOrNull()
        val event = plan.subscription.transition(owner, old, new) ?: return
        val reads =
            object : StoredReads {
                override suspend fun read(place: Place) = record(view.get(codec.wire(place).address()))
            }
        val values = keys + mapOf(StoredReads.slot.name to reads, "row" to row)
        val inputs = plan.inputs.resolveStored(values, view, providerStates) ?: return
        val write = plan.handler.write(event, inputs) ?: return
        // The work keeps its key through every retry and restart, and each key of an event has work of its own.
        execute(view, write, WriteRun(work.key, clock.instant()))
    }

    private suspend fun execute(
        view: StoredView,
        write: com.typewritermc.stored.StoredCall,
        run: WriteRun,
    ) {
        val call =
            when (write) {
                is Write -> codec.encode(write)
                is GuardedWrite -> codec.encode(write)
                else -> error("Unknown stored call")
            }
        val execution = published(view.publication)
        val active = execution?.let { StoredCodec(it.catalog, it.bindings) } ?: codec
        view.execute(active, call, run, execution, occurrence = true)
    }

    private companion object {
        const val PREFIX = "stored-handler:"
    }
}
