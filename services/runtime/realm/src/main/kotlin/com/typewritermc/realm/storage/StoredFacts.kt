package com.typewritermc.realm.storage

import com.typewritermc.stored.Decision
import com.typewritermc.stored.Refused
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** A portable address. The path is canonical serialized ValuePath, including typed map keys. */
internal class StoredAddress(
    val declaration: String,
    keys: Map<String, Set<String>> = emptyMap(),
    val path: String = "[]",
) {
    val keys = keys.toSortedMap().mapValues { (_, owners) -> owners.toSortedSet().toSet() }
    val owners: Set<String> get() = keys.values.flatten().toSet()
    val bindings: List<String> get() = keys.bindings()
    val encoded: String = JsonArray(listOf(JsonPrimitive(declaration), this.keys.json(), JsonPrimitive(path))).toString()

    override fun equals(other: Any?) = other is StoredAddress && encoded == other.encoded

    override fun hashCode() = encoded.hashCode()

    override fun toString() = encoded

    companion object {
        fun decode(encoded: String): StoredAddress {
            val parts = Json.parseToJsonElement(encoded).jsonArray
            return StoredAddress(parts[0].jsonPrimitive.content, parts[1].owners(), parts[2].jsonPrimitive.content)
        }
    }
}

internal data class StoredQuery(
    val declaration: String,
    val partial: Map<String, Set<String>> = emptyMap(),
    val path: String? = null,
) {
    fun matches(address: StoredAddress) =
        address.declaration == declaration && (path == null || path == address.path) &&
            partial.all { (role, identities) -> address.keys[role] == identities }

    val encoded: String get() =
        JsonArray(
            listOf(
                JsonPrimitive(declaration),
                partial.json(),
                path?.let(::JsonPrimitive) ?: kotlinx.serialization.json.JsonNull,
            ),
        ).toString()
    val bindings: List<String> get() = partial.bindings()

    companion object {
        fun decode(encoded: String): StoredQuery {
            val parts = Json.parseToJsonElement(encoded).jsonArray
            return StoredQuery(
                parts[0].jsonPrimitive.content,
                parts[1].owners(),
                parts[2]
                    .takeUnless {
                        it ==
                            kotlinx.serialization.json.JsonNull
                    }?.jsonPrimitive
                    ?.content,
            )
        }
    }
}

internal data class StoredSubmission(
    val engine: String,
    val sequence: Long,
) {
    init {
        require(engine.isNotEmpty())
        require(sequence > 0)
    }

    val encoded get() = JsonArray(listOf(JsonPrimitive(engine), JsonPrimitive(sequence))).toString()
}

internal data class StoredEvaluation(
    val publication: String,
    val owners: Map<String, String>,
    val expected: Map<StoredAddress, JsonElement?>,
    val membership: Map<StoredQuery, Set<StoredAddress>>,
    val changes: Map<StoredAddress, JsonElement?>,
    val refusal: Refused?,
    val absentOwners: Set<String> = emptySet(),
    val reads: Set<StoredAddress> = expected.keys,
    val production: StoredProduction? = null,
    val pending: Set<StoredAddress> = emptySet(),
)

internal data class StoredProduction(
    val key: String,
    val outputs: Set<StoredAddress>,
)

internal class StoredPending(val addresses: Set<StoredAddress>) : RuntimeException("Stored answers are pending")

internal sealed interface StoredCommit {
    data class Decided(
        val decision: Decision,
    ) : StoredCommit

    data object Retry : StoredCommit

    data object OutOfOrder : StoredCommit
}

/** Reads retain their first observed value and become expectations at the short atomic commit boundary. */
internal class StoredView(
    private val repository: StoredRepository,
    val publication: String,
    owners: Map<String, String>,
    private val proposed: Map<StoredAddress, JsonElement?> = emptyMap(),
) {
    private val expected = linkedMapOf<StoredAddress, JsonElement?>()
    private val membership = linkedMapOf<StoredQuery, Set<StoredAddress>>()
    private val changes = linkedMapOf<StoredAddress, JsonElement?>()
    private val reads = linkedSetOf<StoredAddress>()
    private val submittedOwners = owners.keys.toSet()
    private val owners = owners.toMutableMap()

    /** Reads may discover owners. A queued write must never borrow a later lifetime for its targets. */
    fun requireSubmittedOwners(address: StoredAddress) {
        require(submittedOwners.containsAll(address.owners), "Missing owner lifetime")
    }

    private val absentOwners = mutableSetOf<String>()
    private var refusal: Refused? = null
    private var production: StoredProduction? = null
    private val pending = mutableSetOf<StoredAddress>()

    fun get(address: StoredAddress): JsonElement? {
        reads += address
        return readValue(address, ready = true)
    }

    private fun readValue(address: StoredAddress, ready: Boolean): JsonElement? {
        observeOwners(address.owners)
        if (changes.containsKey(address)) return changes[address]
        if (!expected.containsKey(address)) {
            expected[address] =
                if (proposed.containsKey(address)) proposed[address] else try {
                    if (ready) repository.get(address) else repository.expected(address)
                } catch (waiting: StoredPending) {
                    pending += waiting.addresses
                    throw waiting
                }
        }
        return expected[address]
    }

    fun query(query: StoredQuery): Map<StoredAddress, JsonElement> {
        observeOwners(query.partial.values.flatten())
        if (query !in membership) {
            val rows = repository.query(query).toMutableMap()
            proposed.filterKeys(query::matches).forEach { (address, value) ->
                if (value ==
                    null
                ) {
                    rows.remove(address)
                } else {
                    rows[address] = value
                }
            }
            membership[query] = rows.keys.toSet()
            rows.forEach { (address, value) -> if (!expected.containsKey(address)) expected[address] = value }
        }
        val addresses = membership.getValue(query) + changes.keys.filter(query::matches)
        return addresses.mapNotNull { address -> get(address)?.let { address to it } }.toMap()
    }

    fun set(
        address: StoredAddress,
        value: JsonElement?,
    ) {
        readValue(address, ready = false)
        changes[address] = value
    }

    fun require(
        condition: Boolean,
        reason: String,
    ) {
        if (!condition && refusal == null) refusal = Refused(reason)
    }

    fun produce(
        key: String,
        address: StoredAddress?,
        value: JsonElement?,
    ) {
        check(production == null) { "A maintained invocation produces one answer" }
        val next = if (address != null && value != null) setOf(address) else emptySet()
        for (old in repository.outputs(key) - next) {
            if (readValue(old, ready = false) != null) set(old, null)
        }
        if (address != null && value != null) set(address, value)
        production = StoredProduction(key, next)
    }

    private fun observeOwners(identities: Collection<String>) {
        identities.filter { it !in owners && it !in absentOwners }.forEach { owner ->
            val lifetime = repository.lifetime(owner)
            if (lifetime == null) absentOwners += owner else owners[owner] = lifetime
        }
    }

    fun result() =
        StoredEvaluation(
            publication,
            owners.toMap(),
            expected.toMap(),
            membership.toMap(),
            if (refusal == null) changes.toMap() else emptyMap(),
            refusal,
            absentOwners.toSet(),
            reads.toSet(),
            production,
            pending.toSet(),
        )
}

private fun Map<String, Set<String>>.json() =
    JsonObject(toSortedMap().mapValues { (_, owners) -> JsonArray(owners.sorted().map(::JsonPrimitive)) })

private fun Map<String, Set<String>>.bindings() =
    toSortedMap().map { (role, owners) ->
        JsonArray(
            listOf(JsonPrimitive(role), JsonArray(owners.sorted().map(::JsonPrimitive))),
        ).toString()
    }

private fun JsonElement.owners() = jsonObject.mapValues { (_, value) -> value.jsonArray.map { it.jsonPrimitive.content }.toSet() }
