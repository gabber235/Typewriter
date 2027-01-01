package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.events.BoundRuleInputs
import com.typewritermc.events.EngineParts
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleResultHost
import com.typewritermc.events.RuleResultPolicy
import com.typewritermc.events.RuleResultRegistration
import com.typewritermc.events.RuleResults
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.RuleUse
import com.typewritermc.events.StoredRuleHost
import com.typewritermc.events.suppliesRuleInput
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Keys
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredReads
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.storedRuleProviders
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Clock
import kotlin.reflect.KClass
import kotlin.reflect.KType

/** A Stored result policy. Discovery and the shared linker supply the declaration and its inputs. */
@Suppress("LongParameterList")
internal class StoredRuleRuntime private constructor(
    private val repository: StoredRepository,
    catalog: RealmCatalogLease,
    private val parts: EngineParts,
    private val policies: List<StoredWorkPolicy>,
    declarations: List<MaintainedRule<*, *>>,
    private val providers: List<RuleProvider>,
    private val registration: RuleResultRegistration,
    private val providerStates: StoredProviderStates,
    private val keySpace: StoredRuleKeySpace,
    private val clock: Clock,
    private val published: (suspend (String, RealmCatalogLease) -> ExecutionValues)?,
) : AutoCloseable {
    /** The last second in which every passed deadline was admitted. */
    @Volatile
    private var admitted: Long? = null

    private val catalog = catalog
    private val codec = StoredCodec(this.catalog.checked, this.catalog.nativeBindings)
    private val shapes = parts.of(StoredShape::class).associateBy { it.type.classifier }
    private val allProviders = providers + storedRuleProviders(shapes.values.toList())
    private val linker = RuleBindings(allProviders)
    private val rules =
        declarations
            .filter { it.result.isStored() && it.receiver.classifier != com.typewritermc.events.Values::class }
            .map(::link)
            .associateBy { it.rule.id }
    private val maintenance =
        StoredMaintenance(
            repository,
            bindings = { _, _ -> emptyList() },
            evaluate = ::evaluate,
            changed = { event ->
                policies.flatMap { it.changed(event) } +
                    rules.values.flatMap { rule ->
                        event.changes.keys
                            .filter { it.declaration == rule.declaration }
                            .mapNotNull { rule.binding(it) }
                    }
            },
            enumerate = enumerate@{ scan, limit ->
                if (scan.key.startsWith(REFRESH_PREFIX)) {
                    val page = repository.dependencies(scan.cursor, limit)
                    return@enumerate StoredSeedPage(page.bindings, page.cursor, page.finished)
                }
                val policyPage = policies.firstNotNullOfOrNull { it.enumerate(scan, limit) }
                if (policyPage != null) return@enumerate policyPage
                val identity = Json.parseToJsonElement(scan.key.removePrefix(SCAN_PREFIX)).jsonArray
                val rule = rules[identity[0].jsonPrimitive.content]
                if (rule == null || identity[1].jsonPrimitive.content != this.catalog.executionFingerprint ||
                    identity[2].jsonPrimitive.content != repository.publication()
                ) {
                    StoredSeedPage(emptyList(), scan.cursor, true)
                } else {
                    val page = repository.rows(rule.declaration, scan.cursor, limit)
                    StoredSeedPage(page.rows.keys.mapNotNull { rule.binding(it) }, page.cursor ?: scan.cursor, page.finished)
                }
            },
        )

    init {
        require(
            rules.size ==
                parts.of(MaintainedRule::class).count {
                    it.result.isStored() &&
                        it.receiver.classifier != com.typewritermc.events.Values::class
                },
        ) { "Stored rule ids must be unique" }
        validateCycles()
    }

    private val receivers = rules.values.flatMap { rule -> rule.outputDeclarations.map { it to rule.declaration } }.toMap()

    private fun activate() {
        val outputs = receivers.keys + policies.flatMap { it.outputs }
        repository.tell(policies.flatMapTo(linkedSetOf()) { it.told })
        repository.executable(catalog.executionFingerprint, outputs)
    }

    fun install(publication: String): Boolean {
        val scans =
            rules.values.associate { rule ->
                val key =
                    SCAN_PREFIX +
                        JsonArray(
                            listOf(JsonPrimitive(rule.rule.id), JsonPrimitive(catalog.executionFingerprint), JsonPrimitive(publication)),
                        ).toString()
                key to rule.outputDeclarations
            } + policies.flatMap { it.scanKeys(publication).entries }.associate { it.toPair() }
        val allScans = scans + (REFRESH_PREFIX + catalog.executionFingerprint + ":" + publication to emptySet())
        return repository.installScans(publication, allScans.keys, allScans, receivers)
    }

    private val steps: Map<StoredStep, suspend () -> Boolean> =
        mapOf<StoredStep, suspend () -> Boolean>(
            StoredStep.Deadlines to { admitDeadlines(DEADLINE_PAGE) },
            StoredStep.Endings to ::emptyOutdated,
        ) + maintenance.steps

    /** One turn of everything there is to do. A step that [failed] is tried again in the next turn and holds up no other. */
    suspend fun step(failed: StoredStepFailed = { _, failure -> throw failure }): Boolean = steps.runEach(failed)

    /** Stores some of the rows that something which ended is still in as they already read. */
    private suspend fun emptyOutdated(): Boolean {
        val outdated = repository.outdated() ?: return false
        val publication = repository.publication()
        val execution = publication?.let { published?.invoke(it, catalog) }
        val view = repository.view(publication, emptyMap())
        val codec = execution?.let { StoredCodec(it.catalog, it.bindings) } ?: codec
        view.empty(codec, outdated, WriteRun.first(clock.instant()), execution)
        return repository.clean(view.result())
    }

    /** Deadlines and schedules count in seconds, so one look a second is enough, also for one that was stored meanwhile. */
    private suspend fun admitDeadlines(limit: Int): Boolean {
        val now = clock.instant()
        if (now.epochSecond == admitted) return false
        val publication = repository.publication() ?: return false
        val subscriptions = policies.flatMapTo(linkedSetOf()) { it.deadlines(publication) }
        val passed = if (subscriptions.isEmpty()) 0 else repository.admitDeadlines(subscriptions, now, limit)
        val started = policies.count { it.start(publication, now) }
        if (passed < limit) admitted = now.epochSecond
        return passed + started > 0
    }

    override fun close() {
        val closing: List<AutoCloseable> = policies.asReversed() + listOf(providerStates, registration, parts, catalog)
        val failures = closing.mapNotNull { runCatching { it.close() }.exceptionOrNull() }
        failures.firstOrNull()?.let { first ->
            failures.drop(1).forEach(first::addSuppressed)
            throw first
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun link(raw: MaintainedRule<*, *>): LinkedRule {
        val rule = raw as MaintainedRule<Any, Stored>
        val receiver = shape(rule.receiver)
        val keySlots = receiver.inputs.map { RuleSlot(it.name, it.type) } + StoredReads.slot
        val stored =
            rule.inputs.mapNotNull { input ->
                shapes[input.type.classifier]?.let { shape ->
                    StoredInput(input.name, shape as StoredShape<Stored>, linker.link(shape.inputs, keySlots, use = RuleUse.Maintained))
                }
            }
        val slots = keySlots + rule.inputs.filter { input -> stored.any { it.name == input.name } }.map { RuleSlot(it.name, it.type) }
        val inputs = linker.link(rule.inputs, slots, use = RuleUse.Maintained)
        val output =
            checkNotNull(shapes[rule.result.classifier]) {
                "A stored rule requires a concrete addressable result: ${rule.result}"
            } as StoredShape<Stored>
        val outputSlots = keySlots
        val outputKeys = RuleBindings(emptyList()).link(output.inputs, outputSlots, use = RuleUse.Maintained)
        keySpace.register(rule.id, declaration(output), receiver.inputs.mapTo(linkedSetOf()) { it.name }, outputKeys)
        return LinkedRule(rule, receiver, stored, inputs, output, outputKeys)
    }

    @Suppress("UNCHECKED_CAST")
    private fun shape(type: KType): StoredShape<Stored> =
        checkNotNull(shapes[type.classifier]) { "No stored key metadata for $type" } as StoredShape<Stored>

    private inner class LinkedRule(
        val rule: MaintainedRule<Any, Stored>,
        val receiver: StoredShape<Stored>,
        val stored: List<StoredInput>,
        val inputs: BoundRuleInputs,
        val output: StoredShape<Stored>,
        val outputKeys: BoundRuleInputs,
    ) {
        val declaration = declaration(receiver)
        val outputDeclarations =
            shapes.values
                .filter {
                    it.type.suppliesRuleInput(rule.result)
                }.mapTo(linkedSetOf()) { this@StoredRuleRuntime.declaration(it) }

        init {
            require(outputDeclarations.isNotEmpty()) { "No stored output metadata for ${rule.result}" }
        }

        suspend fun binding(address: StoredAddress): StoredDependent? {
            val owners = address.owners.map { owner -> owner to (repository.lifetime(owner) ?: return null) }.toMap()
            val values =
                address.wire().keys.associate { key ->
                    key.role to
                        when (val value = key.value) {
                            is StoredKeyValue.OneWrapper -> codec.identity(value.value)
                            is StoredKeyValue.GroupWrapper -> value.value.map(codec::identity).toSet()
                            else -> error("A stored record is owned by its keys")
                        }
                }
            val output = setOf(outputAddress(values))
            return StoredDependent(JsonArray(listOf(JsonPrimitive(rule.id), JsonPrimitive(address.encoded))).toString(), owners, output)
        }

        suspend fun outputAddress(values: Map<String, Any?>): StoredAddress {
            val supplied = checkNotNull(outputKeys.resolve(values)) { "Stored result keys must resolve before invocation" }
            val shape = output
            val keys = shape.inputs.zip(supplied).associate { (input, value) -> input.name to Owner.of(value) }
            return codec.wire(shape.address(keys)).address()
        }
    }

    private data class StoredInput(
        val name: String,
        val shape: StoredShape<Stored>,
        val keys: BoundRuleInputs,
    )

    private suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        view.usingExecutable(catalog.executionFingerprint)
        val key = work.key
        policies.firstOrNull { it.accepts(key) }?.let {
            it.evaluate(work, view)
            return
        }
        val binding = Json.parseToJsonElement(key).jsonArray
        val rule = rules[binding[0].jsonPrimitive.content]
        if (rule == null) {
            view.retire(key)
            return
        }
        val address = StoredAddress.decode(binding[1].jsonPrimitive.content)
        val receiver = view.get(address)?.let { codec.record(DataValue.serializer.fromJson(it)) }
        if (receiver == null) {
            view.retire(key)
            return
        }
        val keys = rule.receiver.keys(receiver)
        val values: MutableMap<String, Any?> =
            keys.mapValues { (_, key) -> (key as Owner).held }.toMutableMap()
        values[StoredReads.slot.name] =
            object : StoredReads {
                // Pending is availability, not a failed extension invocation.
                @Suppress("SwallowedException")
                override fun peek(place: Place): RuleAnswer<Stored?> {
                    return try {
                        RuleAnswer.Ready(readRecord(place))
                    } catch (waiting: StoredPending) {
                        return RuleAnswer.Pending
                    }
                }

                override suspend fun read(place: Place): Stored? = readRecord(place)

                private fun readRecord(place: Place): Stored? =
                    view.get(codec.wire(place).address())?.let {
                        codec.record(DataValue.serializer.fromJson(it))
                    }
            }
        if (view.reuse(key, rule.outputAddress(values), providerStates)) return
        resolveStoredInputs(rule, values, view)
        val arguments = rule.inputs.resolveStored(values, view, providerStates)
        arguments?.let {
            rule.rule.inputs
                .zip(it)
                .forEach { (input, value) -> values[input.name] = value }
        }
        val expectedOutput = rule.outputAddress(values)
        val result = if (arguments == null) null else rule.rule.run(receiver, arguments)
        if (result == null) {
            view.produce(key, expectedOutput, null)
        } else {
            val shape = shapes.values.singleOrNull { it.type.classifier == result::class }

            @Suppress("UNCHECKED_CAST")
            val output = checkNotNull(shape) { "No stored key metadata for ${result::class}" } as StoredShape<Stored>
            val place = output.address(output.keys(result))
            check(expectedOutput == codec.wire(place).address()) { "A maintained result cannot change its bound keys" }
            view.produce(key, expectedOutput, result, codec, place)
        }
    }

    private suspend fun resolveStoredInputs(
        rule: LinkedRule,
        values: MutableMap<String, Any?>,
        view: StoredView,
    ) {
        for (input in rule.stored) {
            val supplied = input.keys.resolveStored(values, view, providerStates)
            val value =
                if (supplied == null) {
                    null
                } else {
                    val joined =
                        input.shape.inputs
                            .zip(supplied)
                            .associate { (parameter, value) -> parameter.name to Owner.of(value) }
                    val place = codec.wire(input.shape.address(joined)).address()
                    view.get(place)?.let { codec.record(DataValue.serializer.fromJson(it)) }
                }
            values[input.name] = value
        }
    }

    private fun declaration(shape: StoredShape<*>) = codec.wire(Place(shape.declaration, emptyMap(), ValuePath.root)).address().declaration

    private fun validateCycles() {
        val edges =
            rules.values.groupBy { it.rule.result.classifier }.mapValues { (_, producers) ->
                producers
                    .flatMap { producer ->
                        listOf(producer.rule.receiver.classifier) + producer.stored.map { input -> input.shape.type.classifier } +
                            allProviders
                                .filter {
                                    it.id in producer.inputs.providerIds && it.result.classifier in shapes
                                }.map { it.result.classifier }
                    }.toSet()
            }

        fun visit(
            type: kotlin.reflect.KClassifier?,
            path: Set<kotlin.reflect.KClassifier?>,
        ) {
            check(type !in path) { "Stored rule cycle through $type" }
            edges[type].orEmpty().filter { it in edges }.forEach { visit(it, path + type) }
        }
        edges.keys.forEach { visit(it, emptySet()) }
    }

    companion object {
        private const val SCAN_PREFIX = "stored-rule:"

        /** The most passed deadlines one turn admits. */
        private const val DEADLINE_PAGE = 128
        private const val REFRESH_PREFIX = "stored-refresh:"

        operator fun invoke(
            repository: StoredRepository,
            catalog: RealmCatalogLease,
            published: (suspend (String, RealmCatalogLease) -> ExecutionValues)? = null,
            policies: List<StoredWorkPolicy> = emptyList(),
            clock: Clock = Clock.systemUTC(),
        ): StoredRuleRuntime {
            val retained = catalog.retain() as RealmCatalogLease
            val codec = StoredCodec(retained.checked, retained.nativeBindings)
            val services = listOf(repository, codec)
            val parts = EngineParts(retained.engineParts) { type -> services.singleOrNull(type::isInstance) }
            var registration: RuleResultRegistration? = null
            var providerStates: StoredProviderStates? = null
            return runCatching {
                val results = RuleResults(parts.of(MaintainedRule::class), parts.of(RuleResultPolicy::class))
                val installed = results.install(parts.of(RuleResultHost::class)).also { registration = it }
                val declarations = results.forHost(StoredRuleHost::class)
                val providers = parts.of(RuleProvider::class) + installed.providers
                val states = StoredProviderStates(repository, providers).also { providerStates = it }
                val keySpace = StoredRuleKeySpace()
                StoredRuleRuntime(
                    repository,
                    retained,
                    parts,
                    policies + RealmStoredHandlers(codec, parts, providers, states, clock) { id -> published?.invoke(id, retained) } +
                        if (published ==
                            null
                        ) {
                            emptyList()
                        } else {
                            listOf(
                                StoredValuesRules(
                                    repository,
                                    retained,
                                    codec,
                                    parts,
                                    declarations,
                                    providers,
                                    states,
                                    keySpace,
                                    clock,
                                    published,
                                ),
                                VariableEvents(codec, retained, clock, published),
                                DeadlineEvents(repository, codec, retained, clock, published),
                                CalendarEvents(repository, codec, retained, clock, published),
                            )
                        },
                    declarations,
                    providers,
                    installed,
                    states,
                    keySpace,
                    clock,
                    published,
                ).also { it.activate() }
            }.getOrElse { failure ->
                providerStates?.let { runCatching { it.close() }.exceptionOrNull()?.let(failure::addSuppressed) }
                registration?.let { runCatching { it.close() }.exceptionOrNull()?.let(failure::addSuppressed) }
                runCatching { parts.close() }.exceptionOrNull()?.let(failure::addSuppressed)
                retained.close()
                throw failure
            }
        }
    }
}

private fun KType.isStored() = (classifier as? KClass<*>)?.let { Stored::class.java.isAssignableFrom(it.java) } == true
