package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.events.BoundRuleInputs
import com.typewritermc.events.EngineParts
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleLinkException
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.RuleAnswer
import com.typewritermc.identity.Identity
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Keys
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.StoredReads
import com.typewritermc.stored.storedRuleProviders
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.reflect.KClass
import kotlin.reflect.KType

/** A Stored result policy. Discovery and the shared linker supply the declaration and its inputs. */
internal class StoredRuleRuntime private constructor(
    private val repository: StoredRepository,
    catalog: RealmCatalogLease,
    private val parts: EngineParts,
    private val policies: List<StoredWorkPolicy>,
    private val published: (suspend (String, RealmCatalogLease) -> ExecutionValues)?,
) : AutoCloseable {
    private val catalog = catalog
    private val codec = StoredCodec(this.catalog.checked, this.catalog.nativeBindings)
    private val shapes = parts.of(StoredShape::class).associateBy { it.type.classifier }
    private val providers = parts.of(RuleProvider::class)
    private val allProviders = providers + storedRuleProviders(shapes.values.toList())
    private val linker = RuleBindings(allProviders)
    private val rules =
        parts
            .of(MaintainedRule::class)
            .filter { it.result.isStored() }
            .map(::link)
            .associateBy { it.rule.id }
    private val maintenance =
        StoredMaintenance(
            repository,
            bindings = { _, _ -> emptyList() },
            evaluate = ::evaluate,
            changed = { event ->
                policies.flatMap { it.changed(event) } + rules.values.flatMap { rule ->
                    event.changes.keys
                        .filter { it.declaration == rule.declaration }
                        .mapNotNull { rule.binding(it) }
                }
            },
            enumerate = { scan, limit ->
                val identity = Json.parseToJsonElement(scan.key.removePrefix(SCAN_PREFIX)).jsonArray
                val rule = rules[identity[0].jsonPrimitive.content]
                if (rule == null || identity[1].jsonPrimitive.content != this.catalog.generation.value || identity[2].jsonPrimitive.content != repository.publication()) {
                    StoredSeedPage(emptyList(), scan.cursor, true)
                } else {
                    val page = repository.rows(rule.declaration, scan.cursor, limit)
                    StoredSeedPage(page.rows.keys.mapNotNull { rule.binding(it) }, page.cursor ?: scan.cursor, page.finished)
                }
            },
        )

    init {
        require(rules.size == parts.of(MaintainedRule::class).count { it.result.isStored() }) { "Stored rule ids must be unique" }
        validateCycles()
    }

    fun install(publication: String): Boolean = repository.installScans(publication, rules.keys.mapTo(linkedSetOf()) {
        SCAN_PREFIX + JsonArray(listOf(JsonPrimitive(it), JsonPrimitive(catalog.generation.value), JsonPrimitive(publication))).toString()
    })

    suspend fun step(): Boolean = maintenance.step()

    override fun close() {
        try { policies.asReversed().forEach { it.close() } } finally {
            try { parts.close() } finally { catalog.close() }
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
                    StoredInput(input.name, shape as StoredShape<Stored>, linker.link(shape.inputs, keySlots, pure = true))
                }
            }
        val slots = keySlots + rule.inputs.filter { input -> stored.any { it.name == input.name } }.map { RuleSlot(it.name, it.type) }
        val inputs = linker.link(rule.inputs, slots, pure = true)
        val output = shapes[rule.result.classifier] as? StoredShape<Stored>
        val outputSlots = (keySlots + rule.inputs.map { RuleSlot(it.name, it.type) }).distinctBy { it.name }
        val outputKeys = output?.let { resultKeys(it, outputSlots) }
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
        val output: StoredShape<Stored>?,
        val outputKeys: BoundRuleInputs?,
    ) {
        val declaration = declaration(receiver)

        suspend fun binding(address: StoredAddress): StoredDependent? {
            val owners = address.owners.map { owner -> owner to (repository.lifetime(owner) ?: return null) }.toMap()
            val values = address.wire().keys.associate { key -> key.role to when (val owner = key.owner) {
                is skirout.editor.v1.stored.StoredOwner.OneWrapper -> codec.identity(owner.value)
                is skirout.editor.v1.stored.StoredOwner.GroupWrapper -> owner.value.map(codec::identity).toSet()
                else -> error("Unknown stored owner")
            } }
            val output = outputAddress(values)?.let { setOf(it) }.orEmpty()
            return StoredDependent(JsonArray(listOf(JsonPrimitive(rule.id), JsonPrimitive(address.encoded))).toString(), owners, output)
        }

        suspend fun outputAddress(values: Map<String, Any?>): StoredAddress? {
            val supplied = outputKeys?.resolve(values) ?: return null
            val shape = checkNotNull(output)
            val keys = shape.inputs.zip(supplied).associate { (input, value) -> input.name to owner(value) }
            return codec.wire(shape.address(keys)).address()
        }
    }

    private fun resultKeys(shape: StoredShape<*>, slots: List<RuleSlot>): BoundRuleInputs? {
        return try { RuleBindings(emptyList()).link(shape.inputs, slots, pure = true) }
        catch (unbound: RuleLinkException) { return null }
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
        val key = work.key
        policies.firstOrNull { it.accepts(key) }?.let { it.evaluate(work, view); return }
        val binding = Json.parseToJsonElement(key).jsonArray
        val rule = rules[binding[0].jsonPrimitive.content]
        if (rule == null) {
            view.produce(key, null, null)
            return
        }
        val address = StoredAddress.decode(binding[1].jsonPrimitive.content)
        val receiver = view.get(address)?.let { codec.record(DataValue.serializer.fromJson(it)) }
        if (receiver == null) {
            view.produce(key, null, null)
            return
        }
        val keys = rule.receiver.keys(receiver)
        val values: MutableMap<String, Any?> =
            keys
                .mapValues { (_, owner) ->
                    when (owner) {
                        is Owner.One -> owner.identity
                        is Owner.Group -> owner.identities
                    }
                }.toMutableMap()
        values[StoredReads.slot.name] = object : StoredReads {
            override fun peek(place: Place): RuleAnswer<Stored?> {
                return try { RuleAnswer.Ready(readRecord(place)) } catch (waiting: StoredPending) { return RuleAnswer.Pending }
            }
            override suspend fun read(place: Place): Stored? = readRecord(place)
            private fun readRecord(place: Place): Stored? = view.get(codec.wire(place).address())?.let { codec.record(DataValue.serializer.fromJson(it)) }
        }
        for (input in rule.stored) {
            val supplied = input.keys.resolve(values)
            val value =
                if (supplied == null) {
                    null
                } else {
                    val joined =
                        input.shape.inputs
                            .zip(supplied)
                            .associate { (parameter, value) -> parameter.name to owner(value) }
                    val place = codec.wire(input.shape.address(joined)).address()
                    view.get(place)?.let { codec.record(DataValue.serializer.fromJson(it)) }
                }
            values[input.name] = value
        }
        val arguments = rule.inputs.resolve(values)
        arguments?.let { rule.rule.inputs.zip(it).forEach { (input, value) -> values[input.name] = value } }
        val expectedOutput = rule.outputAddress(values)
        val result = if (arguments == null) null else rule.rule.run(receiver, arguments)
        if (result == null) {
            view.produce(key, expectedOutput, null)
        } else {
            val shape = shapes.values.singleOrNull { it.type.classifier == result::class }

            @Suppress("UNCHECKED_CAST")
            val output = checkNotNull(shape) { "No stored key metadata for ${result::class}" } as StoredShape<Stored>
            val place = codec.wire(output.address(output.keys(result))).address()
            check(expectedOutput == null || expectedOutput == place) { "A maintained result cannot change its bound keys" }
            view.produce(key, place, DataValue.serializer.toJson(codec.encode(result)))
        }
    }

    private fun declaration(shape: StoredShape<*>) = codec.wire(Place(shape.declaration, emptyMap(), ValuePath.root)).address().declaration

    private fun owner(value: Any?): Owner =
        when (value) {
            is Identity -> Owner.One(value)
            is Set<*> -> Owner.Group(value.map { checkNotNull(it as? Identity) { "A stored key must contain identities" } }.toSet())
            else -> error("A stored key must be an identity")
        }

    private fun validateCycles() {
        val edges =
            rules.values.groupBy { it.rule.result.classifier }.mapValues { (_, producers) ->
                producers.flatMap { producer ->
                    listOf(producer.rule.receiver.classifier) + producer.stored.map { input -> input.shape.type.classifier } +
                        allProviders.filter { it.id in producer.inputs.providerIds && it.result.classifier in shapes }.map { it.result.classifier }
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

        operator fun invoke(
            repository: StoredRepository,
            catalog: RealmCatalogLease,
            published: (suspend (String, RealmCatalogLease) -> ExecutionValues)? = null,
            policies: List<StoredWorkPolicy> = emptyList(),
        ): StoredRuleRuntime {
            val retained = catalog.retain() as RealmCatalogLease
            val codec = StoredCodec(retained.checked, retained.nativeBindings)
            val services = listOf(repository, codec)
            val parts = EngineParts(retained.engineParts) { type -> services.singleOrNull(type::isInstance) }
            return try {
                StoredRuleRuntime(repository, retained, parts, policies + RealmStoredHandlers(codec, parts), published)
            } catch (failure: Throwable) {
                runCatching { parts.close() }.exceptionOrNull()?.let(failure::addSuppressed)
                retained.close()
                throw failure
            }
        }
    }
}

private fun KType.isStored() = (classifier as? KClass<*>)?.let { Stored::class.java.isAssignableFrom(it.java) } == true
