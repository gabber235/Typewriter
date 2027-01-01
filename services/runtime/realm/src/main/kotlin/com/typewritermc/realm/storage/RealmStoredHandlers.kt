package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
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
import com.typewritermc.stored.Due
import com.typewritermc.stored.Elapsed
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
import skirout.editor.v1.type_catalog.ValuePath

private const val DUE_PREFIX = "due:"

/** Who waits for the time of a value that ends by itself: its own type. */
internal val StoredAddress.dueSubscription: String get() = DUE_PREFIX + declaration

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
    private val plans: Map<String, Plan>
    private val elapsed: Map<String, Plan>

    init {
        val (due, changed) = parts.of(StoredHandler::class).map(::link).partition { it.handler.event == Elapsed::class }
        plans = changed.associateBy { it.id }
        elapsed = due.associateBy { it.subscription.declaration }
        for ((type, handlers) in due.groupBy { it.shape.type }) {
            require(handlers.size == 1) { "Only one handler can end $type, but there are ${handlers.joinToString { it.id }}" }
        }
    }

    private val due = shapes.filter { codec.isDue(it.declaration) }.mapTo(linkedSetOf()) { it.address().dueSubscription }

    override val told = plans.values.mapTo(linkedSetOf()) { it.shape.address().declaration }

    private fun StoredShape<*>.address() = codec.wire(Place(declaration, emptyMap(), ValuePath.root)).address()

    override suspend fun deadlines(publication: String): Set<String> = due

    override fun accepts(key: String) = key.startsWith(PREFIX) || key.startsWith(DUE_PREFIX)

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
                for ((address, change) in event.changes) {
                    if (change !is StoredChange.Told) continue
                    val declaration =
                        StoredDeclaration.serializer.fromJsonCode(address.declaration) as? StoredDeclaration.DeclaredWrapper ?: continue
                    val owners = event.lifetimes.filterKeys(address.owners::contains)
                    if (owners.size != address.owners.size) continue
                    val matching = plans.values.filter { it.matches(declaration.value, change.before, change.after) }
                    for (plan in matching) {
                        add(
                            StoredDependent(
                                "$PREFIX${plan.id}:${event.id}:${address.encoded}",
                                owners,
                                after = mapOf(address to change.after),
                                before = mapOf(address to change.before),
                            ),
                        )
                    }
                }
            }
        }

    private fun Plan.matches(
        declaration: String,
        old: JsonElement?,
        new: JsonElement?,
    ): Boolean = subscription.declaration == declaration && handler.event.isInstance(subscription.transition(null, old, new))

    private fun Plan.keys(row: Stored) = shape.keys(row).mapValues { (_, key) -> (key as Owner).held }

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        work.deadline?.let { return elapse(work, it, view) }
        val plan = plans[work.key.removePrefix(PREFIX).substringBefore(':')] ?: return
        val address = work.after.keys.single()
        val old = record(work.before[address])
        val new = record(work.after[address])
        val row = new ?: old ?: return
        val keys = plan.keys(row)
        val owner = keys.values.filterIsInstance<Identity>().singleOrNull()
        val event = plan.subscription.transition(owner, old, new) ?: return
        run(plan, event, row, view, WriteRun(work.key, clock.instant()))
    }

    /**
     * Ends the value whose time passed, together with what its handler writes. The handler may store it again for later.
     * Unlike an ordinary event, an end cannot skip a handler that misses an input, because the value would be lost.
     */
    private suspend fun elapse(
        work: StoredWork,
        deadline: StoredDeadline,
        view: StoredView,
    ) {
        val due = record(view.get(deadline.address)) as Due? ?: return
        val run = WriteRun(work.key, maxOf(clock.instant(), deadline.at))
        val declaration = StoredDeclaration.serializer.fromJsonCode(deadline.address.declaration) as StoredDeclaration.DeclaredWrapper
        elapsed[declaration.value]?.let { plan ->
            run(plan, Elapsed(plan.subscription, due), due, view, run) { input ->
                view.require(false, "Required input ${input.name}: ${input.type} is missing")
            }
        }
        val next = view.armed(deadline.address)
        if (next == null) {
            view.set(deadline.address, null)
            view.arm(deadline.address, mapOf(deadline.subscription to null))
        } else {
            view.require(
                next.values.all { it == null || it > run.now },
                "A value that ended cannot be stored again for a time that has passed",
            )
        }
    }

    private fun record(value: JsonElement?) = value?.let { codec.record(DataValue.serializer.fromJson(it)) }

    private suspend fun run(
        plan: Plan,
        event: Event,
        row: Stored,
        view: StoredView,
        run: WriteRun,
        missing: (RuleInput) -> Unit = {},
    ) {
        val reads =
            object : StoredReads {
                override suspend fun read(place: Place) = record(view.get(codec.wire(place).address()))
            }
        val values = plan.keys(row) + mapOf(StoredReads.slot.name to reads, "row" to row)
        val inputs = plan.inputs.resolveStored(values, view, providerStates, missing) ?: return
        val write = plan.handler.write(event, inputs) ?: return
        // The work keeps its key through every retry and restart, and each key of an event has work of its own.
        execute(view, write, run)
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
