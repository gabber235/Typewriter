package com.typewritermc.realm.storage

import com.typewritermc.elements.ElementFields
import com.typewritermc.elements.EntryDefinition
import com.typewritermc.formula.execution.ExecutionFieldEvidence
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookFields
import com.typewritermc.library.PageFields
import com.typewritermc.types.Ref
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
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
    val path: InstancePath = InstancePath(),
) {
    fun json() =
        JsonObject(
            mapOf(
                "kind" to JsonPrimitive(kind),
                "at" to ValueLocation.serializer.toJson(at),
                "inputs" to JsonObject(inputs.mapValues { PortableValue.serializer.toJson(it.value) }),
                "answer" to answer,
                "path" to JsonArray(path.segments.map(::JsonPrimitive)),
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
                InstancePath(row.getValue("path").jsonArray.map { it.jsonPrimitive.content }),
            )
        }
    }
}

internal class StoredFieldReads(
    private val execution: ExecutionValues,
    private val view: StoredView,
) {
    /** What the value at [at] says in the copy at [path]. */
    fun read(
        at: ValueLocation,
        inputs: Map<String, Any?>,
        path: InstancePath,
    ): Any? {
        val observed = execution.observe(at, inputs, path)
        view.field(
            StoredFieldEvidence(
                "value",
                at,
                observed.evidence.inputs,
                observed.evidence.answer?.let(PortableValue.serializer::toJson) ?: JsonNull,
                path,
            ),
        )
        return observed.value
    }

    /** A failed gate closes this book. Keep a marker so an edited condition is always retried. */
    fun condition(
        at: ValueLocation,
        inputs: Map<String, Any?>,
        path: InstancePath,
    ): Boolean =
        try {
            read(at, inputs, path) as? Boolean ?: true
        } catch (failure: IllegalStateException) {
            if (failure is java.util.concurrent.CancellationException) throw failure
            view.field(StoredFieldEvidence("failed", at, emptyMap(), JsonNull, path))
            java.util.logging.Logger
                .getLogger(StoredFieldReads::class.java.name)
                .warning("Stored book condition at $at failed: ${failure.message}")
            false
        }

    /**
     * Whether the book of the entry [copy] applies, and for a copy that a use makes every book around it too. A resource that
     * is no entry has no book to ask.
     */
    fun bookApplies(
        copy: ResourceIdentity<*>,
        inputs: Map<String, Any?>,
    ): Boolean {
        val resource = copy.resource.toSkir()
        val path = copy.path
        val record = execution.records[resource] ?: return false
        if (!execution.catalog.isNominalSubtype(record.configuration.definition, EntryDefinition.id)) return true
        val page = read(ValueLocation(resource = resource, path = ElementFields.page.path), inputs, path) as? Ref<*, *> ?: return false
        val book =
            read(ValueLocation(resource = page.target.toSkir(), path = PageFields.book.path), inputs, path) as? Ref<*, *> ?: return false
        return booksAround(book.target.toSkir(), path).all { (around, at) ->
            condition(ValueLocation(resource = around, path = BookFields.condition.path), inputs, at)
        }
    }

    /** The copy of [book] at [path], and then each book that a use around it stands in, with its own path. */
    private fun booksAround(
        book: ResourceId,
        path: InstancePath,
    ): Sequence<Pair<ResourceId, InstancePath>> =
        generateSequence(book to path) { (_, at) ->
            execution.copies?.bookAround(at.segments)?.let { (outer, outside) -> outer to InstancePath(outside) }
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
                    val observed = execution.replay(ExecutionFieldEvidence(prior.at, prior.inputs, answer, prior.path)) ?: return null
                    StoredFieldEvidence(
                        "value",
                        prior.at,
                        observed.evidence.inputs,
                        observed.evidence.answer?.let(PortableValue.serializer::toJson) ?: JsonNull,
                        prior.path,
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
    /** What each row it read held then, as [mark] tells values apart. */
    val direct: Map<StoredAddress, String?>,
    val membership: Map<StoredQuery, Set<StoredAddress>>,
    val fields: List<StoredFieldEvidence>,
    val answers: Map<StoredAddress, JsonElement?>,
    val providers: Map<String, String>,
)
