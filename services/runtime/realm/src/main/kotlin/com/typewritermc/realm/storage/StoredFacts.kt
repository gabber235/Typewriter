package com.typewritermc.realm.storage

import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.execution.Mention
import com.typewritermc.formula.execution.RowReader
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Refused
import com.typewritermc.stored.isThing
import com.typewritermc.stored.restsOn
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeId
import skirout.editor.v1.typed_value.PortableValue
import java.time.Instant

/** A portable address. The path is canonical serialized ValuePath, including typed map keys. */
internal class StoredAddress(
    val declaration: String,
    keys: Map<String, Set<String>> = emptyMap(),
    val path: String = "[]",
) {
    val keys = keys.toSortedMap().mapValues { (_, values) -> values.toSortedSet().toSet() }
    val owners: Set<String> by lazy(LazyThreadSafetyMode.NONE) { keys.owners() }

    /**
     * Everything this row goes with: its owners, the things among its keys, and itself, since the row of a thing goes when
     * that thing ends.
     */
    val within: Set<String> get() = keys.identities() + encoded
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

/** Asks for the rows with the keys in [partial] and, with [holding], for those among them that hold exactly that. */
internal data class StoredQuery(
    val declaration: String,
    val partial: Map<String, Set<String>> = emptyMap(),
    val path: String? = null,
    val holding: JsonElement? = null,
) {
    /** Whether this asks for a row that holds [value] at [address]. */
    fun finds(
        address: StoredAddress,
        value: JsonElement?,
    ) = value != null && matches(address) && (holding == null || holding == value)

    /** Whether this can ask for the row at [address], which depends on what that holds when this says a value. */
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
                path?.let(::JsonPrimitive) ?: JsonNull,
                holding ?: JsonNull,
            ),
        ).toString()
    val bindings: List<String> get() = partial.bindings()

    companion object {
        fun decode(encoded: String): StoredQuery {
            val parts = Json.parseToJsonElement(encoded).jsonArray
            return StoredQuery(
                parts[0].jsonPrimitive.content,
                parts[1].keys(),
                parts[2].takeUnless { it == JsonNull }?.jsonPrimitive?.content,
                parts[3].takeUnless { it == JsonNull },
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

/** What was read of the values that the change numbered [change] had: those of [finds] that found something [gone] by then. */
internal data class StoredCarried(
    val change: Long,
    val finds: Set<String>,
    val gone: Set<String>,
)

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
    val followed: Map<StoredAddress, StoredFollowing> = emptyMap(),
    val event: StoredEvent? = null,
    /** What each row is waited for from now on, by who waits. Null is nothing, and who is left out keeps what they had. */
    val deadlines: Map<StoredAddress, Map<String, Instant?>> = emptyMap(),
    /** What each changed value points to. */
    val mentions: Map<StoredAddress, List<Mention>> = emptyMap(),
    /** What it ends. The changes are what is there after that. */
    val ended: List<StoredEnding> = emptyList(),
    /** What a changed row had before, where that is less than was stored because of what ended. */
    val previous: Map<StoredAddress, JsonElement?> = emptyMap(),
    /** What it gives whoever made it. */
    val kept: Map<String, PortableValue> = emptyMap(),
    /** Those of the [owners] it was made for. It found the others only while it was evaluated. */
    val submitted: Set<String> = owners.keys,
    /** The changed rows that only lost what this ended, whoever they belong to. */
    val emptied: Set<StoredAddress> = emptySet(),
    /** The values of earlier changes it read. */
    val carried: Set<StoredCarried> = emptySet(),
) {
    /** What whoever made it is told once it is stored. */
    val decision: Attempt get() = refusal ?: if (kept.isEmpty()) Committed else Kept(kept)

    /** What whoever follows [address] is told it had before. */
    fun before(address: StoredAddress): JsonElement? = if (address in previous) previous[address] else expected[address]
}

/**
 * The entries that follow a changed variable, and the rows it had [before] and [after] the change that say more than the
 * change itself does: with the default of everything a row did not keep, and what was told of it. A row that is not among
 * them is in the change as it was.
 */
internal data class StoredSubscription(
    val entries: List<ResourceIdentity<*>>,
    val before: Map<StoredAddress, JsonElement?> = emptyMap(),
    val after: Map<StoredAddress, JsonElement?> = emptyMap(),
)

/**
 * The [entry] that follows a variable, started when what a row pointed to ended and that emptied one of these [fields], or
 * anything of it without them. What an override has [hidden] still reads the same.
 */
internal data class StoredFollower(
    val entry: ResourceIdentity<*>,
    val fields: Set<String>? = null,
    val hidden: Set<String> = emptySet(),
) {
    /** A value without fields has none that were [emptied]. */
    fun isStartedBy(emptied: Set<String>): Boolean =
        if (emptied.isEmpty()) hidden.isEmpty() else (emptied - hidden).any { fields == null || it in fields }
}

/**
 * Who follows a changed variable: those the change [started], and those who [wait] for what empties it. What each is told
 * is as [StoredSubscription] says. The change is one of the [rows], the variable's own and the one servers tell about it in.
 */
internal data class StoredFollowing(
    val rows: Set<StoredAddress>,
    val started: List<ResourceIdentity<*>>,
    val waiting: List<StoredFollower> = emptyList(),
    val before: Map<StoredAddress, JsonElement?> = emptyMap(),
    val after: Map<StoredAddress, JsonElement?> = emptyMap(),
) {
    /** Those the change started, or null without any. */
    fun started(): StoredSubscription? = if (started.isEmpty()) null else StoredSubscription(started, before, after)

    /** Those who start because the fields [emptied] became empty before the change, or null without any. */
    fun startedBy(emptied: Set<String>): StoredSubscription? =
        waiting.filter { it.isStartedBy(emptied) }.ifEmpty { null }?.let { started ->
            StoredSubscription(started.map { it.entry }, before, before)
        }
}

/** The [entry] some work ran, whose links start once its outcome is known. */
internal sealed interface StoredEvent {
    val entry: ResourceIdentity<*>

    /** The engines that hold [owner] are told, with what the links are [given], as [WaitingStart.given] keeps it. */
    class ForPlayer(
        override val entry: ResourceIdentity<*>,
        val owner: String,
        private val giving: () -> Map<String, String> = { emptyMap() },
    ) : StoredEvent {
        /** What its links are given, which is known once its changes were made. */
        val given: Map<String, String> get() = giving()
    }

    /** Nobody is there to tell, so the start waits in the row at [waits] until a server takes it. */
    class ForServer(
        override val entry: ResourceIdentity<*>,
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
        val decision: Attempt,
    ) : StoredCommit

    data object Retry : StoredCommit

    data object OutOfOrder : StoredCommit
}

/** Reads rows as formulas do, one with [row] and those of a query with [rows]. */
internal class ViewRows(
    private val row: (StoredAddress) -> JsonElement?,
    private val rows: (StoredQuery) -> Map<StoredAddress, JsonElement>,
) : RowReader {
    override fun row(place: StoredPlace): DataValue? = row(place.address())?.let(DataValue.serializer::fromJson)

    override fun rows(query: StoredPlace): Map<StoredPlace, DataValue> =
        rows(query.query()).entries.associate { (address, row) -> address.wire() to DataValue.serializer.fromJson(row) }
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
    private val followed = linkedMapOf<StoredAddress, StoredFollowing>()
    private val deadlines = linkedMapOf<StoredAddress, Map<String, Instant?>>()
    private val mentions = linkedMapOf<StoredAddress, List<Mention>>()
    private val guards = mutableMapOf<String, Set<StoredAddress>>()
    private val ended = mutableListOf<StoredEnding>()
    private val previous = linkedMapOf<StoredAddress, JsonElement?>()
    private val carried = linkedSetOf<StoredCarried>()
    private var event: StoredEvent? = null

    /** What the changes made here keep for whoever made them. */
    var kept: Map<String, PortableValue> = emptyMap()

    /** The rows it changes only because what they pointed to ended. */
    var emptied: Set<StoredAddress> = emptySet()
    private var production: StoredProduction? = null
    private val pending = mutableSetOf<StoredAddress>()
    private val providers = mutableMapOf<String, String>()
    private var pendingProvider = false
    private var executable = repository.executable()

    /** What formulas of published fields read here. */
    val fieldRows: RowReader = ViewRows(::fieldRow, ::fieldRows)

    /** What the body of a write or a rule reads here. */
    val directRows: RowReader = ViewRows(::get, ::query)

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
        return rows(query, ::get)
    }

    /** The rows [query] asks for, for a formula of a published field, as [fieldRow] is one of them. */
    @Synchronized
    fun fieldRows(query: StoredQuery): Map<StoredAddress, JsonElement> = rows(query, ::fieldRow)

    private fun rows(
        query: StoredQuery,
        read: (StoredAddress) -> JsonElement?,
    ): Map<StoredAddress, JsonElement> {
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
                if (value != null && query.finds(address, value)) rows[address] = value else rows.remove(address)
            }
            membership[query] = rows.keys.toSet()
            rows.forEach { (address, value) -> if (!expected.containsKey(address)) expected[address] = value }
        }
        val addresses = membership.getValue(query) + changes.keys.filter(query::matches)
        return addresses
            .mapNotNull { address ->
                read(address)?.let { address to it }
            }.toMap()
            .filter { (address, value) -> query.finds(address, value) }
    }

    /** The row at [address] as it is stored, also while a rule still has to bring it up to date. */
    @Synchronized
    fun stored(address: StoredAddress): JsonElement? = readValue(address, ready = false)

    /** Changes the row at [address] to [value], which points to [mentioned]. */
    @Synchronized
    fun set(
        address: StoredAddress,
        value: JsonElement?,
        mentioned: List<Mention> = emptyList(),
    ) {
        readValue(address, ready = false)
        changes[address] = value
        mentions[address] = mentioned
    }

    /**
     * The rows a change that ends the thing [identity] has to empty itself: every one of the [guarded] declarations, since
     * those can refuse it, and some of the others.
     */
    @Synchronized
    fun mentioning(
        identity: String,
        guarded: Set<String>,
    ): Set<StoredAddress> {
        val (refusing, others) = repository.mentioning(mentionsOf(identity), guarded)
        guards[identity] = refusing
        return refusing + others
    }

    /** Those of [finds] that find something which ended since the change numbered [change], whose values are read here. */
    @Synchronized
    fun endedSince(
        change: Long,
        finds: Set<String>,
    ): Set<String> = repository.endedSince(change, finds).also { carried += StoredCarried(change, finds, it) }

    /** Ends the thing [identity] with its row at [row], given the [guarded] declarations it was asked about before. */
    @Synchronized
    fun end(
        identity: String,
        row: StoredAddress,
        guarded: Set<String>,
    ) {
        ended += StoredEnding(identity, row, guarded, guards.getValue(identity))
    }

    /** Whoever follows [address] is told it had [value] before, and not what it lost because something ended. */
    @Synchronized
    fun previous(
        address: StoredAddress,
        value: JsonElement?,
    ) {
        previous[address] = value
    }

    /** Binds a change of the variable at [address] to who follows it in this publication. */
    @Synchronized
    fun subscribe(
        address: StoredAddress,
        following: StoredFollowing,
    ) {
        followed[address] = following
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
        mentioned: List<Mention> = emptyList(),
    ) {
        check(production == null) { "A maintained invocation produces one answer" }
        val next = if (address != null) setOf(address) else emptySet()
        for (old in repository.outputs(key) - next) {
            if (readValue(old, ready = false) != null) set(old, null)
        }
        if (address != null) set(address, value, mentioned)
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
                    values.withStoredRows(values.now, stored = probe.fieldRows),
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
            if (proof.direct.any { (input, mark) -> get(input)?.mark() != mark }) return false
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
            followed.toMap(),
            event,
            deadlines.toMap(),
            mentions.toMap(),
            ended.toList(),
            previous.toMap(),
            kept,
            submittedOwners,
            emptied,
            carried.toSet(),
        )
}

private fun Map<String, Set<String>>.json() =
    JsonObject(toSortedMap().mapValues { (_, values) -> JsonArray(values.sorted().map(::JsonPrimitive)) })

/** The first letter of a role whose key owns nothing. */
internal const val PLAIN = 'p'

/** The identities among these keys that have a lifetime. A thing has none, so those are what it rests on. */
private fun Map<String, Set<String>>.owners(): Set<String> = identities().filterNotTo(linkedSetOf()) { it.asThing() != null }

/** Every identity among these keys, and what the things among them rest on. */
private fun Map<String, Set<String>>.identities(): Set<String> =
    filterKeys { !it.startsWith(PLAIN) }.values.flatten().flatMapTo(linkedSetOf()) { identity ->
        listOf(identity) +
            identity
                .asThing()
                ?.restsOn()
                .orEmpty()
                .map { it.ownerKey() }
    }

/** The thing that is stored as this, or null when this is any other identity, which is most of them and quick to tell. */
private fun String.asThing(): DataValue? = if (THING in this) DataValue.serializer.fromJsonCode(this).takeIf { it.isThing } else null

private val THING = (ThingDefinition.id.typeId as TypeId.DeclaredWrapper).value.value

private fun Map<String, Set<String>>.bindings() = toSortedMap().map { (role, values) -> binding(role, values) }

private fun binding(
    role: String,
    values: Set<String>,
) = JsonArray(
    listOf(JsonPrimitive(role), JsonArray(values.sorted().map(::JsonPrimitive))),
).toString()

private fun JsonElement.keys() = jsonObject.mapValues { (_, value) -> value.jsonArray.map { it.jsonPrimitive.content }.toSet() }
