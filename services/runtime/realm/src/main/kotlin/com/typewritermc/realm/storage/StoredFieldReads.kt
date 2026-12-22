package com.typewritermc.realm.storage

import com.typewritermc.elements.ElementFields
import com.typewritermc.elements.EntryDefinition
import com.typewritermc.formula.execution.ExecutionFieldEvidence
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.library.BookFields
import com.typewritermc.library.PageFields
import com.typewritermc.types.Ref
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue
import skirout.kernel.v1.resource_id.ResourceId

/** Persist the answer the body saw, while retaining the field's own underlying reads for invalidation. */
internal data class StoredFieldEvidence(
    val kind: String,
    val at: ValueLocation,
    val inputs: Map<String, PortableValue>,
    val answer: JsonElement,
) {
    fun json() =
        JsonObject(
            mapOf(
                "kind" to JsonPrimitive(kind),
                "at" to ValueLocation.serializer.toJson(at),
                "inputs" to JsonObject(inputs.mapValues { PortableValue.serializer.toJson(it.value) }),
                "answer" to answer,
            ),
        )

    companion object {
        fun decode(json: JsonElement): StoredFieldEvidence {
            val row = json.jsonObject
            return StoredFieldEvidence(
                row.getValue("kind").jsonPrimitive.content,
                ValueLocation.serializer.fromJson(row.getValue("at")),
                row.getValue("inputs").jsonObject.mapValues { PortableValue.serializer.fromJson(it.value) },
                row.getValue("answer"),
            )
        }
    }
}

internal class StoredFieldReads(
    private val execution: ExecutionValues,
    private val view: StoredView,
) {
    fun read(
        at: ValueLocation,
        inputs: Map<String, Any?>,
    ): Any? {
        val observed = execution.observe(at, inputs)
        view.field(
            StoredFieldEvidence(
                "value",
                at,
                observed.evidence.inputs,
                observed.evidence.answer?.let(PortableValue.serializer::toJson) ?: JsonNull,
            ),
        )
        return observed.value
    }

    /** A failed gate closes this book. Keep a marker so an edited condition is always retried. */
    fun condition(
        at: ValueLocation,
        inputs: Map<String, Any?>,
    ): Boolean =
        try {
            read(at, inputs) as? Boolean ?: true
        } catch (failure: IllegalStateException) {
            if (failure is java.util.concurrent.CancellationException) throw failure
            view.field(StoredFieldEvidence("failed", at, emptyMap(), JsonNull))
            java.util.logging.Logger
                .getLogger(StoredFieldReads::class.java.name)
                .warning("Stored book condition at $at failed: ${failure.message}")
            false
        }

    /** Whether the book of the entry [resource] applies. A resource that is no entry has no book to ask. */
    fun bookApplies(
        resource: ResourceId,
        inputs: Map<String, Any?>,
    ): Boolean {
        val record = execution.records[resource] ?: return false
        if (!execution.catalog.isNominalSubtype(record.configuration.definition, EntryDefinition.id)) return true
        val page = read(ValueLocation(resource = resource, path = ElementFields.page.path), inputs) as? Ref<*, *> ?: return false
        val book = read(ValueLocation(resource = page.target.toSkir(), path = PageFields.book.path), inputs) as? Ref<*, *> ?: return false
        return condition(ValueLocation(resource = book.target.toSkir(), path = BookFields.condition.path), inputs)
    }

    fun has(at: ValueLocation): Boolean =
        execution.has(at).also { view.field(StoredFieldEvidence("has", at, emptyMap(), JsonPrimitive(it))) }

    fun items(at: ValueLocation): List<ItemId> =
        execution
            .items(at)
            .also { view.field(StoredFieldEvidence("items", at, emptyMap(), JsonArray(it.map(ItemId.serializer::toJson)))) }

    fun replay(prior: StoredFieldEvidence): StoredFieldEvidence? {
        val next =
            when (prior.kind) {
                "failed" -> {
                    return null
                }

                "value" -> {
                    val answer = prior.answer.takeUnless { it == JsonNull }?.let(PortableValue.serializer::fromJson)
                    val observed = execution.replay(ExecutionFieldEvidence(prior.at, prior.inputs, answer)) ?: return null
                    StoredFieldEvidence(
                        "value",
                        prior.at,
                        observed.evidence.inputs,
                        observed.evidence.answer?.let(PortableValue.serializer::toJson) ?: JsonNull,
                    )
                }

                "has" -> {
                    prior.copy(answer = JsonPrimitive(execution.has(prior.at)))
                }

                "items" -> {
                    prior.copy(answer = JsonArray(execution.items(prior.at).map(ItemId.serializer::toJson)))
                }

                else -> {
                    error("Unknown stored field observation ${prior.kind}")
                }
            }
        view.field(next)
        return next
    }
}

internal data class StoredProof(
    val executable: String?,
    val direct: Map<StoredAddress, JsonElement?>,
    val membership: Map<StoredQuery, Set<StoredAddress>>,
    val fields: List<StoredFieldEvidence>,
    val answers: Map<StoredAddress, JsonElement?>,
    val providers: Map<String, String>,
)
