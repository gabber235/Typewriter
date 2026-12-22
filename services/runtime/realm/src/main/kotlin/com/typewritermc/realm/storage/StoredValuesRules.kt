@file:OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)

package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.events.BoundRuleInputs
import com.typewritermc.events.Context
import com.typewritermc.events.EngineParts
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.RecordRoot
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.RuleUse
import com.typewritermc.events.Values
import com.typewritermc.events.ruleType
import com.typewritermc.events.suppliesRuleInput
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredReads
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.storedRuleProviders
import com.typewritermc.types.Resource
import com.typewritermc.types.catalog.Fit
import com.typewritermc.types.catalog.fits
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Clock
import kotlin.reflect.KClass

/** Stored answers over published resources, with resumable lexicographic products of their identity domains. */
@Suppress("LongParameterList")
internal class StoredValuesRules(
    private val repository: StoredRepository,
    private val catalog: RealmCatalogLease,
    private val codec: StoredCodec,
    parts: EngineParts,
    declarations: List<MaintainedRule<*, *>>,
    providers: List<RuleProvider>,
    private val providerStates: StoredProviderStates,
    private val keySpace: StoredRuleKeySpace,
    private val clock: Clock,
    private val load: suspend (String, RealmCatalogLease) -> ExecutionValues,
) : StoredWorkPolicy {
    private val shapes = parts.of(StoredShape::class)
    private val linker = RuleBindings(providers + storedRuleProviders(shapes))
    private val rules =
        declarations
            .filter {
                it.receiver.classifier == Values::class
            }.map(::link)
            .associateBy { it.rule.id }

    @Suppress("UNCHECKED_CAST")
    private fun link(raw: MaintainedRule<*, *>): Linked {
        val rule = raw as MaintainedRule<Values<Resource>, Stored>
        val resourceType =
            checkNotNull(
                rule.receiver.arguments
                    .single()
                    .type,
            )
        val resourceSlot = RuleSlot("resource", ResourceIdentity::class.ruleType(listOf(resourceType)))
        val receiverSlot = RuleSlot("receiver:${rule.id}", rule.receiver)
        val free =
            linker
                .externalInputs(rule.inputs)
                .filter { input ->
                    input.type.classifier != StoredReads::class && !resourceSlot.type.suppliesRuleInput(input.type) &&
                        !receiverSlot.type.suppliesRuleInput(input.type)
                }.groupBy { it.name }
                .map { (_, inputs) ->
                    val input = inputs.firstOrNull { !it.optional } ?: inputs.first()
                    val type = input.type.classifier as? KClass<*>
                    require(type != null && Identity::class.java.isAssignableFrom(type.java)) {
                        "Stored rule ${rule.id} cannot enumerate ${input.name}: ${input.type}"
                    }
                    input
                }
        val slots = listOf(resourceSlot, receiverSlot, StoredReads.slot) + free.map { RuleSlot(it.name, it.type) }
        val inputs = linker.link(rule.inputs, slots, use = RuleUse.Maintained)
        val output =
            checkNotNull(shapes.singleOrNull { it.type.classifier == rule.result.classifier }) {
                "A stored rule requires a concrete addressable result: ${rule.result}"
            } as StoredShape<Stored>
        val outputKeys = RuleBindings(emptyList()).link(output.inputs, slots, use = RuleUse.Maintained)
        val declaration = codec.wire(Place(output.declaration, emptyMap(), ValuePath.root)).address().declaration
        keySpace.register(rule.id, declaration, setOf("resource") + free.map { it.name }, outputKeys)
        return Linked(rule, free, inputs, output, outputKeys)
    }

    private inner class Linked(
        val rule: MaintainedRule<Values<Resource>, Stored>,
        val free: List<RuleInput>,
        val inputs: BoundRuleInputs,
        val output: StoredShape<Stored>,
        val outputKeys: BoundRuleInputs,
    ) {
        suspend fun output(values: Map<String, Any?>): StoredAddress {
            val keys = checkNotNull(outputKeys.resolve(values)) { "Stored result keys must resolve before invocation" }
            val shape = output
            return codec.wire(shape.address(shape.inputs.zip(keys).associate { (input, value) -> input.name to owner(value) })).address()
        }

        val declarations =
            shapes.filter { it.type.suppliesRuleInput(rule.result) }.mapTo(linkedSetOf()) {
                codec.wire(Place(it.declaration, emptyMap(), ValuePath.root)).address().declaration
            }

        init {
            require(declarations.isNotEmpty()) { "No stored output metadata for ${rule.result}" }
        }
    }

    override val outputs = rules.values.flatMap { it.declarations }.toSet()

    override fun scanKeys(publication: String): Map<String, Set<String>> =
        rules.values.associate {
            scanKey(it.rule.id, publication, emptyMap()) to it.declarations
        }

    override fun accepts(key: String) = key.startsWith(WORK)

    override suspend fun changed(event: StoredInvalidation): List<StoredDependent> {
        val publication = repository.publication() ?: return emptyList()
        for (encoded in event.population) {
            val identity = codec.identity(DataValue.serializer.fromJsonCode(encoded))
            for (rule in rules.values) {
                rule.free.forEachIndexed { index, input ->
                    if ((input.type.classifier as KClass<*>).isInstance(identity)) {
                        val scan = scanKey(rule.rule.id, publication, mapOf(index + 1 to encoded), event.id)
                        repository.installScans(publication, setOf(scan), mapOf(scan to rule.declarations), incremental = true)
                    }
                }
            }
        }
        return emptyList()
    }

    override suspend fun enumerate(
        scan: StoredScan,
        limit: Int,
    ): StoredSeedPage? {
        if (!scan.key.startsWith(SCAN)) return null
        val parts = Json.parseToJsonElement(scan.key.removePrefix(SCAN)).jsonArray
        val rule = rules[parts[0].jsonPrimitive.content]
        val publication = parts[2].jsonPrimitive.content
        if (rule == null || parts[1].jsonPrimitive.content != catalog.executionFingerprint || repository.publication() != publication) {
            return StoredSeedPage(emptyList(), scan.cursor, true)
        }
        val execution = load(publication, catalog)
        val resources =
            execution.records
                .filter { (_, record) ->
                    execution.catalog.fits(record.configuration, checkNotNull(rule.rule.resourceMatch), owner = null) == Fit.YES
                }.keys
                .map { resource ->
                    val identity = ResourceIdentity<Resource>(com.typewritermc.types.ResourceId(resource.value))
                    codec.encode(identity).ownerKey()
                }.sorted()
        resources.forEach { if (repository.lifetime(it) == null) repository.admit(it) }
        val fixed = parts[3].jsonObject.mapKeys { it.key.toInt() }.mapValues { it.value.jsonPrimitive.content }

        val domains = Domains(rule, resources, fixed, limit)
        val product = StoredBindingProduct(rule.free.size + 1, domains::next)
        var cursor = scan.cursor?.let { Json.parseToJsonElement(it).jsonArray.map { it.jsonPrimitive.content } }
        val seeds = mutableListOf<StoredDependent>()
        repeat(limit) {
            val next = product.next(cursor) ?: return StoredSeedPage(seeds, cursor?.encoded(), true)
            cursor = next
            val owners = next.mapNotNull { owner -> repository.lifetime(owner)?.let { owner to it } }.toMap()
            if (!owners.keys.containsAll(next)) return@repeat
            val values = values(rule, next)
            val output = rule.output(values)
            val key = WORK + JsonArray(listOf(JsonPrimitive(rule.rule.id), JsonArray(next.map(::JsonPrimitive)))).toString()
            seeds += StoredDependent(key, owners, setOf(output))
        }
        return StoredSeedPage(seeds, cursor?.encoded(), false)
    }

    private inner class Domains(
        val rule: Linked,
        val resources: List<String>,
        val fixed: Map<Int, String>,
        val pageSize: Int,
    ) {
        private val identities = rule.free.map { IdentityCursor(it, pageSize) }

        fun next(
            index: Int,
            after: String?,
        ): String? {
            fixed[index]?.let { return it.takeIf { after == null && repository.lifetime(it) != null } }
            if (index == 0) return resources.firstOrNull { after == null || it > after }
            return identities[index - 1].next(after)
        }
    }

    private inner class IdentityCursor(
        input: RuleInput,
        private val pageSize: Int,
    ) {
        private val type = input.type.classifier as KClass<*>
        private val buffered = ArrayDeque<String>()
        private var cursor: String? = null
        private var last: String? = null
        private var finished = false

        fun next(after: String?): String? {
            if (after != last) {
                buffered.clear()
                cursor = after
                last = after
                finished = false
            }
            while (buffered.isEmpty()) {
                if (finished) return null
                val page = repository.population(cursor, pageSize)
                buffered.addAll(page.filter { type.isInstance(codec.identity(DataValue.serializer.fromJsonCode(it))) })
                finished = page.size < pageSize
                cursor = page.lastOrNull() ?: cursor
            }
            return buffered.removeFirst().also { last = it }
        }
    }

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        val key = Json.parseToJsonElement(work.key.removePrefix(WORK)).jsonArray
        val rule = rules[key[0].jsonPrimitive.content]
        if (rule == null) {
            view.retire(work.key)
            return
        }
        val selected = key[1].jsonArray.map { it.jsonPrimitive.content }
        val values = values(rule, selected).toMutableMap()
        val resource = values.getValue("resource") as ResourceIdentity<Resource>
        val execution =
            load(view.publication, catalog).withStoredRows(clock.evaluationTime()) { place ->
                view.get(place.address())?.let(DataValue.serializer::fromJson)
            }
        val published =
            execution.records[
                skirout.kernel.v1.resource_id
                    .ResourceId(value = resource.resource.value),
            ]
        if (published == null ||
            execution.catalog.fits(published.configuration, checkNotNull(rule.rule.resourceMatch), owner = null) != Fit.YES
        ) {
            view.retire(work.key)
            return
        }
        values[StoredReads.slot.name] =
            object : StoredReads {
                override suspend fun read(place: Place): Stored? =
                    view.get(codec.wire(place).address())?.let { codec.record(DataValue.serializer.fromJson(it)) }
            }
        val fields = StoredFieldReads(execution, view)
        val subject = subject(values)
        val protagonist = protagonist(values)

        fun fieldInputs() = if (protagonist == null) values else values + mapOf("protagonist" to protagonist)
        val scope =
            object : Values<Resource> {
                override val resource = resource
                override val subject = subject
                override val context get() = values.values.filterNotNull().fold(Context.EMPTY) { context, value -> context.with(value) }
                override val reader =
                    object : ResourceReader {
                        private fun at(
                            scope: RecordRoot,
                            path: ValuePath,
                        ): ValueLocation {
                            require(scope is Values<*> && scope.resource == resource) { "A stored rule reads only its bound resource" }
                            return ValueLocation(
                                resource =
                                    skirout.kernel.v1.resource_id
                                        .ResourceId(value = resource.resource.value),
                                path = path,
                            )
                        }

                        override suspend fun read(
                            scope: RecordRoot,
                            path: ValuePath,
                        ): Any? = fields.read(at(scope, path), fieldInputs())

                        override suspend fun has(
                            scope: RecordRoot,
                            path: ValuePath,
                        ) = fields.has(at(scope, path))

                        override suspend fun items(
                            scope: RecordRoot,
                            path: ValuePath,
                        ) = fields.items(at(scope, path))
                    }
            }
        values["receiver:${rule.rule.id}"] = scope
        val boundOutput = rule.output(values)
        if (view.reuse(work.key, boundOutput, providerStates, execution)) return
        val arguments = rule.inputs.resolveStored(values, view, providerStates)
        arguments?.let { resolved ->
            rule.rule.inputs
                .zip(resolved)
                .forEach { (input, value) -> values[input.name] = value }
        }
        val expected = rule.output(values)
        val applicable = bookApplies(execution, fields, resource, fieldInputs())
        val result = if (arguments == null || !applicable) null else rule.rule.run(scope, arguments)
        if (result == null) {
            view.produce(work.key, expected, null)
        } else {
            @Suppress("UNCHECKED_CAST")
            val shape =
                checkNotNull(
                    shapes.singleOrNull {
                        it.type.classifier == result::class
                    },
                ) { "No stored output metadata for ${result::class}" } as StoredShape<Stored>
            val address = codec.wire(shape.address(shape.keys(result))).address()
            check(expected == address) { "A maintained result cannot change its bound keys" }
            view.produce(work.key, address, DataValue.serializer.toJson(codec.encode(result)))
        }
    }

    private fun subjects(values: Map<String, Any?>): List<Identity> =
        values.values
            .filterIsInstance<Identity>()
            .filterNot { it is ResourceIdentity<*> }
            .distinct()

    private fun subject(values: Map<String, Any?>): Identity? =
        (values["subject"] as? Identity) ?: (values["protagonist"] as? Identity) ?: subjects(values).singleOrNull()

    private fun protagonist(values: Map<String, Any?>): Protagonist? =
        (values["protagonist"] as? Protagonist) ?: subjects(values).filterIsInstance<Protagonist>().singleOrNull()

    private fun bookApplies(
        execution: ExecutionValues,
        fields: StoredFieldReads,
        resource: ResourceIdentity<*>,
        inputs: Map<String, Any?>,
    ): Boolean {
        val id =
            skirout.kernel.v1.resource_id
                .ResourceId(value = resource.resource.value)
        val record = execution.records[id] ?: return false
        if (!execution.catalog.isNominalSubtype(record.configuration.definition, com.typewritermc.elements.EntryDefinition.id)) return true
        val page =
            fields.read(
                ValueLocation(resource = id, path = com.typewritermc.elements.ElementFields.page.path),
                inputs,
            ) as? com.typewritermc.types.Ref<*, *>
                ?: return false
        val book =
            fields.read(
                ValueLocation(
                    resource =
                        skirout.kernel.v1.resource_id
                            .ResourceId(value = page.target.value),
                    path = com.typewritermc.library.PageFields.book.path,
                ),
                inputs,
            ) as? com.typewritermc.types.Ref<*, *>
                ?: return false
        return fields.condition(
            ValueLocation(
                resource =
                    skirout.kernel.v1.resource_id
                        .ResourceId(value = book.target.value),
                path = com.typewritermc.library.BookFields.condition.path,
            ),
            inputs,
        )
    }

    private fun values(
        rule: Linked,
        selected: List<String>,
    ): Map<String, Any?> =
        mapOf("resource" to codec.identity(DataValue.serializer.fromJsonCode(selected.first()))) +
            rule.free
                .mapIndexed {
                    index,
                    input,
                    ->
                    input.name to codec.identity(DataValue.serializer.fromJsonCode(selected[index + 1]))
                }.toMap()

    private fun scanKey(
        rule: String,
        publication: String,
        fixed: Map<Int, String>,
        event: Long? = null,
    ) = SCAN +
        JsonArray(
            listOf(
                JsonPrimitive(rule),
                JsonPrimitive(catalog.executionFingerprint),
                JsonPrimitive(publication),
                JsonObject(fixed.mapKeys { it.key.toString() }.mapValues { JsonPrimitive(it.value) }),
                JsonPrimitive(event),
            ),
        ).toString()

    private fun owner(value: Any?): Owner =
        when (value) {
            is Identity -> Owner.One(value)
            is Set<*> -> Owner.Group(value.map { it as Identity }.toSet())
            else -> error("A stored key must be an identity")
        }

    private fun List<String>.encoded() = JsonArray(map(::JsonPrimitive)).toString()

    companion object {
        private const val SCAN = "stored-values-scan:"
        private const val WORK = "stored-values-work:"
    }
}

/** Cursor traversal never materializes the product of independent identity domains. */
private class StoredBindingProduct(
    private val width: Int,
    private val nextValue: (Int, String?) -> String?,
) {
    fun next(previous: List<String>?): List<String>? {
        val values = previous?.toMutableList() ?: MutableList(width) { "" }
        var index = if (previous == null) 0 else width - 1
        while (index >= 0) {
            val candidate = nextValue(index, values[index].takeIf { it.isNotEmpty() })
            if (candidate == null) {
                values[index] = ""
                index--
            } else {
                values[index] = candidate
                index++
                while (index < width) {
                    val first = nextValue(index, null) ?: break
                    values[index] = first
                    index++
                }
                if (index == width) return values
                values[index] = ""
                index--
            }
        }
        return null
    }
}
