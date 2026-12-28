package com.typewritermc.realm.storage

import com.typewritermc.events.RuleAnswer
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
import java.time.Instant

/** A portable address. The path is canonical serialized ValuePath, including typed map keys. */
internal class StoredAddress(
    val declaration: String,
    keys: Map<String, Set<String>> = emptyMap(),
    val path: String = "[]",
) {
    val keys = keys.toSortedMap().mapValues { (_, values) -> values.toSortedSet().toSet() }
    val owners: Set<String> get() = keys.owners()
    val bindings: List<String> get() =
        buildList {
            addAll(keys.bindings())
            for ((role, members) in keys) {
                if (role.startsWith("g")) {
                    for (member in members) add(binding("1" + role.drop(1), setOf(member)))
                }
            }
        }
    val encoded: String = JsonArray(listOf(JsonPrimitive(declaration), this.keys.json(), JsonPrimitive(path))).toString()

    override fun equals(other: Any?) = other is StoredAddress && encoded == other.encoded

    override fun hashCode() = encoded.hashCode()

    override fun toString() = encoded

    companion object {
        fun decode(encoded: String): StoredAddress {
            val parts = Json.parseToJsonElement(encoded).jsonArray
            return StoredAddress(parts[0].jsonPrimitive.content, parts[1].keys(), parts[2].jsonPrimitive.content)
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
            partial.all { (role, identities) ->
                address.keys[role] == identities ||
                    (role.startsWith("1") && identities.singleOrNull() in address.keys["g" + role.drop(1)].orEmpty())
            }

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
                parts[1].keys(),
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
    /** The publication it was evaluated in, or null in a realm that has none yet. */
    val publication: String?,
    val owners: Map<String, String>,
    val expected: Map<StoredAddress, JsonElement?>,
    val membership: Map<StoredQuery, Set<StoredAddress>>,
    val changes: Map<StoredAddress, JsonElement?>,
    val refusal: Refused?,
    val absentOwners: Set<String> = emptySet(),
    val reads: Set<StoredAddress> = expected.keys,
    val production: StoredProduction? = null,
    val pending: Set<StoredAddress> = emptySet(),
    val providers: Map<String, String> = emptyMap(),
    val pendingProvider: Boolean = false,
    val executable: String? = null,
    val fields: List<StoredFieldEvidence> = emptyList(),
    val directReads: Set<StoredAddress> = reads,
    val directMembership: Set<StoredQuery> = membership.keys,
    val subscribers: Map<StoredAddress, StoredSubscription> = emptyMap(),
    val event: StoredEvent? = null,
    /** What each row is waited for from now on, by who waits. Null is nothing, and who is left out keeps what they had. */
    val deadlines: Map<StoredAddress, Map<String, Instant?>> = emptyMap(),
)

/**
 * The entries that follow a changed variable, and what a reader had [before] and [after] the change with the default of
 * everything the row did not keep. Null is a row that kept everything, and one whose default could not be read.
 */
internal data class StoredSubscription(
    val entries: List<String>,
    val before: JsonElement? = null,
    val after: JsonElement? = null,
)

/** The [entry] some work ran, whose links start once its outcome is known. */
internal sealed interface StoredEvent {
    val entry: String

    /** The engines that hold [owner] are told. */
    data class ForPlayer(
        override val entry: String,
        val owner: String,
    ) : StoredEvent

    /** Nobody is there to tell, so the start waits in the row at [waits] until a server takes it. */
    class ForServer(
        override val entry: String,
        val waits: StoredAddress,
        /** That row once this start is in it, given the row before and why the changes were refused. */
        val added: (row: JsonElement?, refusal: String?) -> JsonElement,
    ) : StoredEvent
}

internal data class StoredProduction(
    val key: String,
    val outputs: Set<StoredAddress>,
    val active: Boolean = true,
)

internal class StoredPending(
    val addresses: Set<StoredAddress>,
) : RuntimeException("Stored answers are pending")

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
    /** The publication this reads in, or null in a realm that has none yet. */
    val selected: String?,
    owners: Map<String, String>,
    private val proposed: Map<StoredAddress, JsonElement?> = emptyMap(),
    /** The last change whoever made the write had seen. */
    private val seen: Long = 0,
) {
    /** The publication, for work that only a published realm has. */
    val publication: String get() = checkNotNull(selected) { "No active stored publication" }

    private val expected = linkedMapOf<StoredAddress, JsonElement?>()
    private val membership = linkedMapOf<StoredQuery, Set<StoredAddress>>()
    private val changes = linkedMapOf<StoredAddress, JsonElement?>()
    private val reads = linkedSetOf<StoredAddress>()
    private val directReads = linkedSetOf<StoredAddress>()
    private val directMembership = linkedSetOf<StoredQuery>()
    private val fields = mutableListOf<StoredFieldEvidence>()
    private val submittedOwners = owners.keys.toSet()
    private val owners = owners.toMutableMap()

    /**
     * A queued write must never borrow a later lifetime for its targets. It says the lifetimes it was made for. An owner it
     * finds only while it runs, as when a value it reads names another one by now, must have been there when it was made.
     */
    fun requireSubmittedOwners(address: StoredAddress) {
        val found = address.owners - submittedOwners
        observeOwners(found)
        require(found.all { owner -> repository.began(owner)?.let { it <= seen } == true }, "Missing owner lifetime")
    }

    fun requireExistingOwners(address: StoredAddress) {
        observeOwners(address.owners)
        require(owners.keys.containsAll(address.owners), "Owner does not exist")
    }

    private val absentOwners = mutableSetOf<String>()
    private var refusal: Refused? = null
    private val subscribers = linkedMapOf<StoredAddress, StoredSubscription>()
    private val deadlines = linkedMapOf<StoredAddress, Map<String, Instant?>>()
    private var event: StoredEvent? = null
    private var production: StoredProduction? = null
    private val pending = mutableSetOf<StoredAddress>()
    private val providers = mutableMapOf<String, String>()
    private var pendingProvider = false
    private var executable = repository.executable()

    fun usingExecutable(fingerprint: String) {
        executable = fingerprint
    }

    @Synchronized
    fun provider(id: String): String {
        val token = repository.providerToken(id)
        if (token == null) {
            pendingProvider = true
            throw StoredPending(emptySet())
        }
        val prior = providers.putIfAbsent(id, token)
        if (prior != null && prior != token) pendingProvider = true
        return token
    }

    @Synchronized
    fun provider(
        id: String,
        expected: RuleAnswer<String>,
    ): String {
        val actual = provider(id)
        if (expected !is RuleAnswer.Ready || actual != expected.value) {
            pendingProvider = true
            throw StoredPending(emptySet())
        }
        return actual
    }

    @Synchronized
    fun get(address: StoredAddress): JsonElement? {
        directReads += address
        return fieldRow(address)
    }

    /**
     * The row at [address] for a formula of a published field. The field's own evidence proves it, so it is no direct
     * read. Evaluation calls this from threads of its own, so nothing may hold this view while it waits for a formula.
     */
    @Synchronized
    fun fieldRow(address: StoredAddress): JsonElement? {
        reads += address
        return readValue(address, ready = true)
    }

    private fun readValue(
        address: StoredAddress,
        ready: Boolean,
    ): JsonElement? {
        observeOwners(address.owners)
        if (changes.containsKey(address)) return changes[address]
        if (!expected.containsKey(address)) {
            expected[address] =
                if (proposed.containsKey(address)) {
                    proposed[address]
                } else {
                    try {
                        if (ready) repository.get(address) else repository.expected(address)
                    } catch (waiting: StoredPending) {
                        pending += waiting.addresses
                        throw waiting
                    }
                }
        }
        return expected[address]
    }

    @Synchronized
    fun query(query: StoredQuery): Map<StoredAddress, JsonElement> {
        directMembership += query
        observeOwners(query.partial.owners())
        if (query !in membership) {
            val rows =
                try {
                    repository.query(query).toMutableMap()
                } catch (waiting: StoredPending) {
                    pending += waiting.addresses
                    throw waiting
                }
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

    @Synchronized
    fun set(
        address: StoredAddress,
        value: JsonElement?,
    ) {
        readValue(address, ready = false)
        changes[address] = value
    }

    /** Binds a change of [address] to who follows it in this publication. */
    @Synchronized
    fun subscribe(
        address: StoredAddress,
        subscription: StoredSubscription,
    ) {
        subscribers[address] = subscription
    }

    /** From this change on, everyone in [moments] waits for their moment at [address], or for nothing when it is null. */
    @Synchronized
    fun arm(
        address: StoredAddress,
        moments: Map<String, Instant?>,
    ) {
        deadlines[address] = moments
    }

    /** What this change makes the row at [address] waited for, or null when it leaves that row alone. */
    @Synchronized
    fun armed(address: StoredAddress): Map<String, Instant?>? = deadlines[address]

    /** The links of [event] start once this work is done, whatever comes of its changes. */
    @Synchronized
    fun follow(event: StoredEvent) {
        this.event = event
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
        val next = if (address != null) setOf(address) else emptySet()
        for (old in repository.outputs(key) - next) {
            if (readValue(old, ready = false) != null) set(old, null)
        }
        if (address != null) set(address, value)
        production = StoredProduction(key, next)
    }

    @Synchronized
    fun field(evidence: StoredFieldEvidence) {
        fields += evidence
    }

    /** A probe is discarded on any mismatch, so obsolete branches never pollute a fresh execution. */
    suspend fun reuse(
        key: String,
        address: StoredAddress,
        providerStates: StoredProviderStates,
        execution: com.typewritermc.formula.execution.ExecutionValues? = null,
    ): Boolean {
        val proof = repository.proof(key) ?: return false
        if (proof.executable != executable || proof.answers.keys != setOf(address)) return false
        val probe = StoredView(repository, selected, owners.toMap())
        if (proof.fields.isNotEmpty() && execution == null) return false
        val reader =
            execution?.let { values ->
                StoredFieldReads(
                    values.withStoredRows(values.now) { place ->
                        probe.fieldRow(place.address())?.let(skirout.editor.v1.type_catalog.DataValue.serializer::fromJson)
                    },
                    probe,
                )
            }
        if (!probe.matches(proof, reader, providerStates)) return false
        adopt(probe)
        produce(key, address, proof.answers.getValue(address))
        return true
    }

    /** A changed field schema needs a fresh body, and a pending old branch must not pin that body. */
    @Suppress("SwallowedException")
    private suspend fun matches(
        proof: StoredProof,
        reader: StoredFieldReads?,
        providerStates: StoredProviderStates,
    ): Boolean {
        try {
            providerStates.capture(this, proof.providers.mapValues { RuleAnswer.Ready(it.value) })
            if (proof.direct.any { (input, value) -> get(input) != value }) return false
            if (proof.membership.any { (query, members) -> this.query(query).keys != members }) return false
            if (proof.fields.any { old -> reader?.replay(old)?.answer != old.answer }) return false
        } catch (waiting: StoredPending) {
            return false
        } catch (changed: IllegalArgumentException) {
            return false
        } catch (changed: IllegalStateException) {
            return false
        }
        return true
    }

    @Synchronized
    private fun adopt(probe: StoredView) {
        expected.putAll(probe.expected)
        membership.putAll(probe.membership)
        reads.addAll(probe.reads)
        directReads.addAll(probe.directReads)
        directMembership.addAll(probe.directMembership)
        fields.addAll(probe.fields)
        owners.putAll(probe.owners)
        absentOwners.addAll(probe.absentOwners)
        providers.putAll(probe.providers)
    }

    fun retire(key: String) {
        produce(key, null, null)
        production = checkNotNull(production).copy(active = false)
    }

    private fun observeOwners(identities: Collection<String>) {
        identities.filter { it !in owners && it !in absentOwners }.forEach { owner ->
            val lifetime = repository.lifetime(owner)
            if (lifetime == null) absentOwners += owner else owners[owner] = lifetime
        }
    }

    @Synchronized
    fun result() =
        StoredEvaluation(
            selected,
            owners.toMap(),
            expected.toMap(),
            membership.toMap(),
            if (refusal == null) changes.toMap() else emptyMap(),
            refusal,
            absentOwners.toSet(),
            reads.toSet(),
            production,
            pending.toSet(),
            providers.toMap(),
            pendingProvider,
            executable,
            fields.toList(),
            directReads.toSet(),
            directMembership.toSet(),
            subscribers.toMap(),
            event,
            deadlines.toMap(),
        )
}

private fun Map<String, Set<String>>.json() =
    JsonObject(toSortedMap().mapValues { (_, values) -> JsonArray(values.sorted().map(::JsonPrimitive)) })

/** The first letter of a role whose key owns nothing. */
internal const val PLAIN = 'p'

private fun Map<String, Set<String>>.owners(): Set<String> = filterKeys { !it.startsWith(PLAIN) }.values.flatten().toSet()

private fun Map<String, Set<String>>.bindings() = toSortedMap().map { (role, values) -> binding(role, values) }

private fun binding(
    role: String,
    values: Set<String>,
) = JsonArray(
    listOf(JsonPrimitive(role), JsonArray(values.sorted().map(::JsonPrimitive))),
).toString()

private fun JsonElement.keys() = jsonObject.mapValues { (_, value) -> value.jsonArray.map { it.jsonPrimitive.content }.toSet() }
