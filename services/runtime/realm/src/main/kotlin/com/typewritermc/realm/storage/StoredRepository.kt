package com.typewritermc.realm.storage

import com.surrealdb.RecordId
import com.surrealdb.Surreal
import com.surrealdb.Transaction
import com.surrealdb.Value
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.execution.Mention
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Refused
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onSubscription
import kotlinx.coroutines.flow.update
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.typed_value.PortableValue
import java.time.Clock
import java.time.Instant
import java.util.UUID

private const val DEMAND_BATCH = 128

/** How many rows a change that ends something empties itself. The rest reads as empty at once and is cleaned up after. */
private const val EMPTIED_AT_ONCE = 500

private const val KEPT_REFUSALS = 10_000

/** The engines the realm admitted because the topology attached them. */
private const val ATTACHED_ENGINES = "attached-engines"

/** What ends with its owner, beside the values themselves. */
private val ENDING_WITH_OWNER =
    listOf(
        ListLookup.WorkOwners,
        ListLookup.DependencyOwners,
        ListLookup.ProductionOwners,
        ListLookup.BindingErrorOwners,
        ListLookup.RefusalOwners,
    )

private enum class StoredAdmission { ADMITTED, OBSOLETE, CONFLICT, WAITING }

private val storedLog =
    java.util.logging.Logger
        .getLogger(StoredRepository::class.java.name)

/** What a change says of a row it changed. */
internal sealed interface StoredChange {
    /** Only that it did. Whoever hears of it reads the row as it is by then, and a later change is one of its own. */
    data object Moved : StoredChange

    /** What the row was [before] and [after] it, for whoever acts on this very change, however late that is. */
    data class Told(
        val before: JsonElement?,
        val after: JsonElement?,
    ) : StoredChange
}

internal data class StoredInvalidation(
    val id: Long,
    val changes: Map<StoredAddress, StoredChange>,
    val population: Set<String> = emptySet(),
    val cursor: String? = null,
    val lifetimes: Map<String, String> = emptyMap(),
    val providers: Set<String> = emptySet(),
    /** Who followed each changed variable when the write was decided. */
    val subscribers: Map<StoredAddress, StoredSubscription> = emptyMap(),
    /** The deadlines that led to this change at once. */
    val led: Set<String> = emptySet(),
)

/** What one write did to the rows, and what it was decided with, as [StoredInvalidation] keeps it. */
private class ChangedRows(
    val changes: Map<StoredAddress, JsonElement?> = emptyMap(),
    val before: Map<StoredAddress, JsonElement?> = emptyMap(),
    val subscribers: Map<StoredAddress, StoredSubscription> = emptyMap(),
    val led: Set<String> = emptySet(),
)

internal data class StoredWork(
    val key: String,
    val token: String,
    val owners: Map<String, String>,
    val earliest: Long,
    val before: Map<StoredAddress, JsonElement?>,
    val after: Map<StoredAddress, JsonElement?> = emptyMap(),
    /** The moment this work runs for, when it does not run for a change. */
    val deadline: StoredDeadline? = null,
    /** The deadlines that led to this work at once, with its own. */
    val led: Set<String> = emptySet(),
) {
    /** Whether this work runs once for something that happened, instead of keeping an answer up to date. */
    val occurrence: Boolean get() = after.isNotEmpty() || deadline != null
}

/** Why the work of one occurrence was refused. Nothing tries it again, so this is all that is left of it. */
internal data class StoredRefusal(
    val key: String,
    val reason: String,
    val at: Instant,
)

/** What the change numbered [change] came to in [event], for its player when they are there to see it. Nothing keeps it. */
internal data class StoredOutcome(
    val change: Long,
    val event: StoredEvent.ForPlayer,
    val refusal: String?,
)

internal data class StoredDependent(
    val key: String,
    val owners: Map<String, String>,
    val outputs: Set<StoredAddress> = emptySet(),
    val after: Map<StoredAddress, JsonElement?> = emptyMap(),
    /** What this work sees from before the change, where that is not the row itself. */
    val before: Map<StoredAddress, JsonElement?> = emptyMap(),
    /** Whether it asks what ended since the change, so that this stays known until it ran. */
    val asksWhatEnded: Boolean = false,
)

internal data class StoredSnapshot(
    val stream: String,
    val sequence: Long,
    val prefix: Long,
    val rows: Map<StoredAddress, JsonElement>,
    val lifetimes: Map<String, String>,
    val pending: Set<StoredAddress> = emptySet(),
)

internal data class StoredScan(
    val key: String,
    val token: String,
    val cursor: String?,
    val done: Boolean,
)

internal data class StoredDependencyPage(
    val bindings: List<StoredDependent>,
    val cursor: String?,
    val finished: Boolean,
)

internal data class StoredRowPage(
    val rows: Map<StoredAddress, JsonElement>,
    val cursor: String?,
    val finished: Boolean,
)

/** All extension evaluation happens outside these database transactions. Stored values have no row revisions. */
internal class StoredRepository(
    private val database: Surreal,
    private val clock: Clock = Clock.systemUTC(),
    private val keptRefusals: Int = KEPT_REFUSALS,
    private val emptiedAtOnce: Int = EMPTIED_AT_ONCE,
) {
    private val mutableUpdates = MutableSharedFlow<Unit>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val updates: Flow<Unit> = mutableUpdates

    /** The only schedules that may start a moment, or null while every one may. */
    @Volatile private var startable: Set<String>? = null
    private val mutableOutcomes =
        MutableSharedFlow<StoredOutcome>(extraBufferCapacity = 1_024, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val outcomes: Flow<StoredOutcome> = mutableOutcomes

    /** The declarations of which a change is told in full, or null while nobody said which, when every change is. */
    @Volatile private var told: Set<String>? = null

    /** From now on a change says what it made of a row only for [declarations], and for a variable someone follows. */
    fun tell(declarations: Set<String>) {
        told = declarations
    }

    /** How often the rows of each declaration changed since this realm started. */
    private val revisions = MutableStateFlow<Map<String, Long>>(emptyMap())

    /** Signals at once, and again after each change of a row of one of [declarations]. Changes close together can be one. */
    fun changes(declarations: Set<String>): Flow<Unit> =
        revisions
            .map { revisions -> declarations.map { revisions[it] } }
            .distinctUntilChanged()
            .map { }

    fun view(
        publication: String?,
        owners: Map<String, String>,
        proposed: Map<StoredAddress, JsonElement?> = emptyMap(),
        seen: Long = 0,
    ) = StoredView(this, publication, owners.toMap(), proposed.toMap(), seen)

    fun publication(
        id: String,
        scanKeys: Set<String> = emptySet(),
    ) = database.inTransaction { transaction ->
        val changed = transaction.selectedPublication() != id
        transaction.selectStoredPublication(id, clock.instant())
        scanKeys.forEach { transaction.startScan(it, restart = changed) }
    }

    /** When [publication] was selected, or null when another one is by now. */
    fun publishedAt(publication: String): Instant? =
        database.inPreviewTransaction { transaction ->
            val selected = transaction.record("stored_state", "publication")
            if (selected.string("value") == publication) selected.long("number")?.let(Instant::ofEpochMilli) else null
        }

    fun publication(): String? = database.inPreviewTransaction { it.selectedPublication() }

    fun installScans(
        publication: String,
        keys: Set<String>,
        outputs: Map<String, Set<String>> = emptyMap(),
        receivers: Map<String, String> = emptyMap(),
        incremental: Boolean = false,
    ): Boolean =
        database
            .inTransaction { transaction ->
                if (transaction.selectedPublication() != publication) return@inTransaction false
                if (!incremental) transaction.discovery(publication, outputs.values.flatten().toSet(), receivers)
                keys.forEach { key ->
                    transaction.startScan(key, restart = false)
                    transaction
                        .query(
                            "UPDATE \$record SET outputs = \$outputs;",
                            mapOf(
                                "record" to RecordId("stored_scan", key),
                                "outputs" to outputs[key].orEmpty().toList(),
                            ),
                        ).take(0)
                }
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    fun executable(): String? = database.inPreviewTransaction { it.executableFingerprint() }

    private fun Transaction.discovery(
        publication: String?,
        outputs: Set<String>,
        receivers: Map<String, String>,
    ) {
        val previous = rows("SELECT VALUE id FROM stored_discovery;").map { it.getRecordId().id.string }
        (previous - outputs).forEach { delete("stored_discovery", it) }
        for (output in outputs) {
            put("stored_discovery", output, mapOf("publication" to publication, "source" to (receivers[output] ?: "population")))
        }
    }

    fun executable(
        fingerprint: String,
        outputs: Set<String> = emptySet(),
    ): Boolean =
        database
            .inTransaction { transaction ->
                if (transaction.executableFingerprint() == fingerprint) return@inTransaction false
                transaction.put("stored_state", "executable", mapOf("value" to fingerprint))
                transaction.discovery(null, outputs, emptyMap())
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    fun providerState(
        id: String,
        state: RuleAnswer<String>,
    ): Boolean =
        database
            .inTransaction { transaction ->
                val token = (state as? RuleAnswer.Ready)?.value
                val previous = transaction.record("stored_provider", id)
                if (!previous.isNone && !previous.isNull && previous.string("token") == token) return@inTransaction false
                transaction.put("stored_provider", id, mapOf("token" to token))
                transaction.journal(ChangedRows(), providers = setOf(id))
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    fun providerToken(id: String): String? = database.inPreviewTransaction { it.record("stored_provider", id).string("token") }

    /** The change that began the current lifetime of [owner], or null when it has none. */
    fun began(owner: String): Long? = database.inPreviewTransaction { it.record("stored_owner", owner).long("since") }

    fun lifetime(owner: String): String? = database.inPreviewTransaction { it.lifetimeOf(owner) }

    fun follow(
        engine: String,
        demand: List<StoredQuery>,
        requestedOwners: Set<String>,
    ): StoredSnapshot =
        database.inTransaction { transaction ->
            val stream =
                transaction.record("stored_state", "stream").string("value") ?: UUID.randomUUID().toString().also {
                    transaction.put("stored_state", "stream", mapOf("value" to it))
                }
            val readiness = mutableMapOf<StoredAddress, Boolean>()
            val rows = demand.flatMap { transaction.queryRows(it).entries }.associate { it.key to it.value }
            val pending = demand.flatMap { transaction.pendingQuery(it, emptySet(), readiness) }.toSet()
            transaction.promote(pending)

            StoredSnapshot(
                stream,
                transaction.record("stored_state", "sequence").long("number") ?: 0L,
                transaction.record("stored_progress", engine).long("prefix") ?: 0L,
                rows,
                requestedOwners
                    .mapNotNull { owner ->
                        transaction.lifetimeOf(owner)?.let { owner to it }
                    }.toMap(),
                pending,
            )
        }

    fun admit(
        owner: String,
        parents: Set<String> = emptySet(),
    ): String = database.inTransaction { it.admit(owner, parents) }.also { mutableUpdates.tryEmit(Unit) }

    /**
     * Admits every engine in [attached], and ends each engine an earlier call admitted that is not in it any more,
     * together with everything stored for it. What it admitted is durable, so an engine that left while this realm was
     * down ends too. An engine this never admitted is left alone.
     */
    fun admitEngines(attached: Set<String>) {
        val before =
            database.inPreviewTransaction { it.record("stored_state", ATTACHED_ENGINES).string("value") }?.let {
                Json.parseToJsonElement(it).jsonArray.mapTo(linkedSetOf()) { owner -> owner.jsonPrimitive.content }
            }
        // The record changes last, so a stop in between ends the rest at the next start.
        (before.orEmpty() - attached).forEach { purge(it, forget = true) }
        database.inTransaction { transaction ->
            attached.forEach { transaction.admit(it) }
            transaction.put(
                "stored_state",
                ATTACHED_ENGINES,
                mapOf("value" to JsonArray(attached.sorted().map(::JsonPrimitive)).toString()),
            )
        }
        mutableUpdates.tryEmit(Unit)
    }

    fun admitSession(
        owner: String,
        session: String,
        key: String,
        claim: String,
    ) {
        database.inTransaction { transaction ->
            val marker = "session:$key"
            if (transaction.record("stored_state", marker).string("value") != claim) {
                transaction.put("stored_state", marker, mapOf("value" to claim))
                transaction.admit(owner)
                transaction.admit(session, setOf(owner))
            }
        }
        mutableUpdates.tryEmit(Unit)
    }

    private fun Transaction.admit(
        owner: String,
        parents: Set<String> = emptySet(),
    ): String {
        val existing = record("stored_owner", owner)
        existing.string("lifetime")?.let {
            require(existing.strings("parents").toSet() == parents) { "Identity ownership changed during a lifetime" }
            return it
        }
        require(parents.all { lifetimeOf(it) != null }) { "Missing identity owner" }
        val lifetime = UUID.randomUUID().toString()
        beginLifetime(owner, lifetime, parents.toList())
        journal(ChangedRows(), population = setOf(owner))
        return lifetime
    }

    private fun Transaction.beginLifetime(
        owner: String,
        lifetime: String,
        parents: List<String>,
    ) {
        val since = lastChange() + 1
        put("stored_owner", owner, mapOf("lifetime" to lifetime, "parents" to parents, "since" to since))
    }

    fun population(): Set<String> =
        database.inPreviewTransaction { transaction ->
            transaction.rows("SELECT VALUE id FROM stored_owner;").map { it.getRecordId().id.string }.toSet()
        }

    fun population(
        after: String?,
        limit: Int,
    ): List<String> =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            val query =
                if (after == null) {
                    "SELECT VALUE id FROM stored_owner ORDER BY id LIMIT \$limit;"
                } else {
                    "SELECT VALUE id FROM stored_owner WHERE id > \$after ORDER BY id LIMIT \$limit;"
                }
            val parameters = mutableMapOf<String, Any?>("limit" to limit)
            if (after != null) parameters["after"] = RecordId("stored_owner", after)
            transaction.rows(query, parameters).map { it.getRecordId().id.string }
        }

    fun prefix(engine: String): Long = database.inPreviewTransaction { it.record("stored_progress", engine).long("prefix") ?: 0L }

    fun decision(submission: StoredSubmission): Attempt? = database.inPreviewTransaction { it.decision(submission) }

    fun get(address: StoredAddress): JsonElement? =
        database.inPreviewTransaction {
            if (it.pending(address, emptySet())) throw StoredPending(setOf(address))
            it.get(address)
        }

    fun expected(address: StoredAddress): JsonElement? = database.inPreviewTransaction { it.get(address) }

    fun query(query: StoredQuery): Map<StoredAddress, JsonElement> =
        database.inPreviewTransaction {
            val pending = it.pendingQuery(query, emptySet(), mutableMapOf())
            if (pending.isNotEmpty()) throw StoredPending(pending)
            it.queryRows(query)
        }

    fun rows(
        declaration: String,
        after: String?,
        limit: Int,
    ): StoredRowPage =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            val query =
                "SELECT * FROM stored_value WHERE declaration = \$declaration" + (if (after == null) "" else " AND address > \$after") +
                    " ORDER BY address LIMIT \$limit;"
            val parameters = mutableMapOf<String, Any?>("declaration" to declaration, "limit" to limit + 1)
            if (after != null) parameters["after"] = after
            val candidates = transaction.rows(query, parameters)
            val page = transaction.read(candidates.take(limit))
            StoredRowPage(page.present(), page.lastOrNull()?.address?.encoded, candidates.size <= limit)
        }

    fun outputs(key: String): Set<StoredAddress> =
        database.inPreviewTransaction { transaction ->
            transaction
                .rows("SELECT VALUE address FROM stored_production WHERE key = \$key;", mapOf("key" to key))
                .map { StoredAddress.decode(it.getString()) }
                .toSet()
        }

    fun commit(
        submission: StoredSubmission,
        evaluation: StoredEvaluation,
    ): StoredCommit =
        database
            .inTransaction { transaction ->
                transaction.decision(submission)?.let { return@inTransaction StoredCommit.Decided(it) }
                val prefix = transaction.record("stored_progress", submission.engine).long("prefix") ?: 0L
                if (submission.sequence != prefix + 1) return@inTransaction StoredCommit.OutOfOrder
                val refusal = transaction.ownerFailure(evaluation) ?: transaction.maintainedFailure(evaluation.changes.keys)
                if (refusal == null && !transaction.valid(evaluation)) return@inTransaction StoredCommit.Retry
                val decision = refusal ?: evaluation.decision
                if (decision !is Refused) transaction.apply(evaluation)
                transaction.put("stored_decision", submission.encoded, decision.fields())
                transaction.put("stored_progress", submission.engine, mapOf("prefix" to submission.sequence))
                StoredCommit.Decided(decision)
            }.also { if (it is StoredCommit.Decided) mutableUpdates.tryEmit(Unit) }

    private fun Transaction.descendants(owner: String): Set<String> {
        val seen = linkedSetOf(owner)
        var parents = listOf(owner)
        while (parents.isNotEmpty()) {
            val children = rows("${ListLookup.OwnerParents.asking("VALUE id")};", mapOf("parents" to parents))
            parents = children.map { it.getRecordId().id.string }.filter(seen::add)
        }
        return seen
    }

    /**
     * Takes everything of [owner] and empties what points to them, whatever a requirement says. They are gone when this
     * [forget]s them, and otherwise begin again. Either way nothing that was evaluated before can still be stored.
     */
    fun purge(
        owner: String,
        forget: Boolean,
        expectedLifetime: String? = null,
    ): Boolean =
        database
            .inTransaction { transaction ->
                val current = transaction.lifetimeOf(owner) ?: return@inTransaction false
                if (expectedLifetime != null && current != expectedLifetime) return@inTransaction false
                transaction.purge(transaction.descendants(owner), forget, transaction.lastChange())
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    /**
     * Takes every row of [affected] but the [kept] ones, and empties what pointed to them up to the change numbered [last].
     * They are gone when this [forget]s them, and otherwise begin again.
     */
    private fun Transaction.purge(
        affected: Set<String>,
        forget: Boolean,
        last: Long,
        kept: Set<StoredAddress> = emptySet(),
    ) {
        val before = endBindings(affected, kept)
        val lifetimes =
            (affected + before.keys.flatMap { it.owners }).associateWith {
                checkNotNull(lifetimeOf(it))
            }
        if (forget) {
            affected.forEach { delete("stored_owner", it) }
        } else {
            val renewed = affected.associateWith { UUID.randomUUID().toString() }
            for ((identity, lifetime) in renewed) {
                beginLifetime(identity, lifetime, record("stored_owner", identity).strings("parents"))
            }
            renewDeadlines(kept, renewed)
        }
        journal(ChangedRows(before.keys.associateWith { null }, before), affected, lifetimes)
        empty(affected.flatMapTo(linkedSetOf(), ::mentionsOf), last)
    }

    /**
     * What a reset of [owner] can be refused by, given the [guarded] declarations and those of things that are [made], or null
     * when they are gone.
     */
    fun resetScope(
        owner: String,
        guarded: Set<String>,
        made: Set<String>,
    ): ResetScope? = database.inPreviewTransaction { it.resetScope(owner, guarded, made) }

    private fun Transaction.resetScope(
        owner: String,
        guarded: Set<String>,
        made: Set<String>,
    ): ResetScope? {
        if (lifetimeOf(owner) == null) return null
        val affected = descendants(owner)
        val judged = owned(affected, guarded) + guards(affected.flatMapTo(linkedSetOf(), ::mentionsOf), guarded)
        return ResetScope(affected, judged, if (judged.isEmpty()) emptySet() else owned(affected, made))
    }

    /** Every row that one of [finds] finds. */
    fun pointing(finds: Set<String>): Set<StoredAddress> = database.inPreviewTransaction { it.mentioning(finds) }

    /** Those of [finds] that find something which ended since the change numbered [change] was made. */
    fun endedSince(
        change: Long,
        finds: Set<String>,
    ): Set<String> = database.inPreviewTransaction { it.endedSince(change, finds) }

    /** Those of [addresses] that no rule keeps up to date. */
    fun unmaintained(addresses: Set<StoredAddress>): Set<StoredAddress> = database.inPreviewTransaction { it.unmaintained(addresses) }

    /** Whether [reset] is still what a reset of [owner] comes to, while they have [lifetime]. */
    fun holds(
        owner: String,
        lifetime: String,
        reset: StoredReset,
    ): Boolean = database.inPreviewTransaction { it.holds(owner, lifetime, reset) }

    private fun Transaction.holds(
        owner: String,
        lifetime: String,
        reset: StoredReset,
    ): Boolean =
        lifetimeOf(owner) == lifetime &&
            resetScope(owner, reset.judges.guarded, reset.judges.made) == reset.judges.scope &&
            mentioning(reset.remains.mentions) == reset.remains.pointing &&
            ownerFailure(reset.evaluation) == null && valid(reset.evaluation)

    /** Resets [owner] as [reset] was judged. Gives false when that does not hold any more. */
    fun commit(
        owner: String,
        lifetime: String,
        reset: StoredReset,
    ): Boolean =
        database
            .inTransaction { transaction ->
                if (!transaction.holds(owner, lifetime, reset)) return@inTransaction false
                val last = transaction.lastChange()
                transaction.restate(reset.evaluation)
                transaction.apply(reset.evaluation)
                transaction.purge(reset.judges.scope.affected, forget = false, last, reset.remains.kept.keys)
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    /** Stores the rows [evaluation] leaves as they were again, so that they keep what they point to when its owner ends. */
    private fun Transaction.restate(evaluation: StoredEvaluation) {
        val same = evaluation.changes.filter { (address, row) -> evaluation.expected[address] == row }
        journalEmptied(same.keys, evaluation)
        val at = lastChange() + 1
        same.forEach { (address, row) -> if (row != null) put(address, row, evaluation.mentions[address].orEmpty(), at) }
    }

    /** Whoever writes [rows] calls this first: a row that was not cleaned up yet became empty before, which is a change of its own. */
    private fun Transaction.journalEmptied(
        rows: Set<StoredAddress>,
        evaluation: StoredEvaluation,
        led: Set<String> = emptySet(),
    ) {
        val outdated = stored(rows).filter { it.outdated }
        if (outdated.isNotEmpty()) journal(emptied(outdated, evaluation, led))
    }

    /** Makes what [finds] finds read as empty, and tells whoever reads such rows at once. */
    private fun Transaction.empty(
        finds: Set<String>,
        last: Long,
    ) {
        val declarations = endMentions(finds, last)
        revisions.update { it + declarations.associateWith { declaration -> (it[declaration] ?: 0L) + 1 } }
    }

    /** The rows a change that ends something has to empty itself: all of the [guarded] ones, and some others. */
    fun mentioning(
        finds: Set<String>,
        guarded: Set<String>,
    ): Pair<Set<StoredAddress>, Set<StoredAddress>> =
        database.inPreviewTransaction { it.guards(finds, guarded) to it.unguarded(finds, guarded, emptiedAtOnce) }

    /** Some of the rows that keep something which ended, or null when there is none left. */
    fun outdated(): Set<StoredAddress>? =
        database.inTransaction { transaction ->
            transaction.outdated(emptiedAtOnce)?.mapTo(linkedSetOf()) { StoredAddress.decode(checkNotNull(it.string("address"))) }
        }

    /**
     * Stores the outdated rows among the changes of [evaluation] as they already read. That is a change for whoever follows
     * one, in which it was empty before too. Gives false when one of them changed since it was evaluated.
     */
    fun clean(evaluation: StoredEvaluation): Boolean =
        database
            .inTransaction { transaction ->
                if (!transaction.valid(evaluation)) return@inTransaction false
                val at = transaction.lastChange() + 1
                val rows = transaction.stored(evaluation.changes.keys).filter { it.outdated }
                for (row in rows) {
                    if (row.value == null) {
                        transaction.delete("stored_value", row.address.encoded)
                    } else {
                        transaction.put(row.address, row.value, row.mentions, at)
                    }
                }
                val change = transaction.journal(emptied(rows, evaluation))
                transaction.arm(evaluation, emptySet(), clock.instant()) { change }
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    /** The change in which [rows] became empty, for whoever follows them in [evaluation]. */
    private fun emptied(
        rows: List<StoredRow>,
        evaluation: StoredEvaluation,
        led: Set<String> = emptySet(),
    ): ChangedRows {
        val values = rows.associate { it.address to it.value }
        val followers =
            rows.mapNotNull { row ->
                evaluation.followed[row.address]?.startedBy(row.emptied)?.let { row.address to it }
            }
        return ChangedRows(values, values, followers.toMap(), led)
    }

    /**
     * Deletes the rows that go with each of [ended], with everything that was still to run for them, and gives what they
     * held. What happened to them before does not start anything any more.
     */
    private fun Transaction.take(ended: List<StoredEnding>): Map<StoredAddress, JsonElement> {
        if (ended.isEmpty()) return emptyMap()
        val gone = ended.flatMapTo(linkedSetOf()) { listOf(it.identity, it.row.encoded) }
        val taken = endBindings(gone)
        for (waiting in rows("SELECT * FROM stored_invalidation WHERE subscribers != '{}';")) {
            val followers = decodeSubscribers(text(waiting, "subscribers"))
            val left = followers.filterKeys { address -> address.within.none(gone::contains) }
            if (left.size == followers.size) continue
            query(
                "UPDATE ONLY \$record SET subscribers = \$subscribers;",
                mapOf("record" to waiting.getObject().get("id").getRecordId(), "subscribers" to held(encodeSubscribers(left))),
            ).take(0)
        }
        return taken
    }

    /**
     * Deletes every row of [affected] but the [kept] ones, with everything that was still to run for them, and gives what those
     * rows held. One that already reads as empty goes too, and held nothing.
     */
    private fun Transaction.endBindings(
        affected: Set<String>,
        kept: Set<StoredAddress> = emptySet(),
    ): Map<StoredAddress, JsonElement> {
        val owners = affected.toList()
        val theirs = mapOf("owner_keys" to owners)
        val claimed =
            rows("${ListLookup.ProductionOwners.asking("VALUE address")};", theirs).mapTo(hashSetOf()) {
                StoredAddress.decode(it.getString())
            }
        val found = read(rows("${ListLookup.ValueOwners.asking("*")};", mapOf("owners" to owners))) + stored(claimed)
        val going = found.filter { it.address !in kept }
        going.forEach { delete("stored_value", it.address.encoded) }
        for (lookup in ENDING_WITH_OWNER) query("DELETE (${lookup.asking("VALUE id")});", theirs).take(0)
        // A row that stays still waits for its moments.
        val ending = "${ListLookup.DeadlineOwners.asking("VALUE id")} AND address NOT IN \$kept"
        query("DELETE ($ending);", theirs + ("kept" to kept.map { it.encoded })).take(0)
        return going.present()
    }

    /** Pages are durable until explicitly acknowledged after all affected bindings have been scheduled. */
    fun invalidations(limit: Int): List<StoredInvalidation> =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            transaction
                .rows("SELECT * FROM stored_invalidation ORDER BY sequence LIMIT \$limit;", mapOf("limit" to limit))
                .map { row ->
                    StoredInvalidation(
                        checkNotNull(row.long("sequence")),
                        decodeChanges(transaction.text(row, "changes")),
                        row.strings("population").toSet(),
                        row.string("cursor"),
                        decodeOwners(transaction.text(row, "lifetimes")),
                        row.strings("providers").toSet(),
                        decodeSubscribers(transaction.text(row, "subscribers")),
                        decodeTrail(checkNotNull(row.string("led"))),
                    )
                }
        }

    fun acknowledge(invalidation: Long) = database.inTransaction { it.delete("stored_invalidation", invalidation.toString()) }

    fun proof(key: String): StoredProof? =
        database.inPreviewTransaction { transaction ->
            val row = transaction.record("stored_dependency", key)
            if (row.isNone || row.isNull) return@inPreviewTransaction null
            val evidence = transaction.evidence(row)
            StoredProof(
                row.string("executable"),
                marksOf(evidence.getValue("direct_expected")),
                membershipOf(evidence.getValue("direct_membership")),
                evidence.getValue("fields").jsonArray.map(StoredFieldEvidence::decode),
                rowsOf(evidence.getValue("answers")),
                ownersOf(evidence.getValue("providers")),
            )
        }

    /** Publication refresh visits previous bindings too, including removed rules and receivers. */
    fun dependencies(
        after: String?,
        limit: Int,
    ): StoredDependencyPage =
        database.inPreviewTransaction { transaction ->
            val rows =
                listOf("stored_dependency", "stored_binding_error")
                    .flatMap { table ->
                        transaction.rows(
                            "SELECT * FROM $table" + (if (after == null) "" else " WHERE key > \$cursor") +
                                " ORDER BY key LIMIT \$limit;",
                            mapOf("cursor" to after, "limit" to limit + 1),
                        )
                    }.distinctBy { it.string("key") }
                    .sortedBy { it.string("key") }
            val page = rows.take(limit)
            StoredDependencyPage(
                page.map {
                    StoredDependent(checkNotNull(it.string("key")), decodeOwners(checkNotNull(it.string("owners"))))
                },
                page.lastOrNull()?.string("key"),
                rows.size <= limit,
            )
        }

    fun dependencyPage(
        invalidation: StoredInvalidation,
        limit: Int,
    ): StoredDependencyPage =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            val addresses = invalidation.changes.keys
            val candidates = transaction.dependents(invalidation, limit + 1)
            val page = candidates.take(limit)
            val bindings =
                page
                    .filter { row ->
                        row.strings("exact").any { encoded -> addresses.any { it.encoded == encoded } } ||
                            row.strings("queries").any { encoded -> addresses.any(StoredQuery.decode(encoded)::matches) } ||
                            row.strings("observed_owner_keys").any { it in invalidation.population } ||
                            row.strings("providers").any { it in invalidation.providers }
                    }.map { StoredDependent(checkNotNull(it.string("key")), decodeOwners(checkNotNull(it.string("owners")))) }
            StoredDependencyPage(bindings, page.lastOrNull()?.string("key"), candidates.size <= limit)
        }

    /** The first [limit] dependencies by key, after where [invalidation] is, that hold something it changed. */
    private fun Transaction.dependents(
        invalidation: StoredInvalidation,
        limit: Int,
    ): List<Value> {
        val addresses = invalidation.changes.keys
        val changed =
            mapOf(
                ListLookup.DependencyExact to addresses.map { it.encoded },
                ListLookup.DependencyDeclarations to addresses.map { it.declaration }.distinct(),
                ListLookup.DependencyObservedOwners to invalidation.population.toList(),
                ListLookup.DependencyProviders to invalidation.providers.toList(),
            ).filterValues { it.isNotEmpty() }
        if (changed.isEmpty()) return emptyList()
        // One question about several lists reads the whole table, so each is asked on its own. No list gives more than [limit]
        // of them, and the database puts them together, since only it knows the order it compares the cursor by. It sorts the
        // keys and not the rows, since it leaves a list of ids as it is.
        val page = (if (invalidation.cursor == null) "" else " AND key > \$cursor") + " ORDER BY key LIMIT \$limit"
        val found = changed.keys.joinToString { "(${it.asking("id, key")}$page)" }
        return rows(
            "SELECT * FROM (SELECT id, key FROM array::distinct(array::concat($found)) ORDER BY key LIMIT \$limit).id;",
            changed.mapKeys { (lookup, _) -> lookup.list } + mapOf("cursor" to invalidation.cursor, "limit" to limit),
        )
    }

    fun advanceInvalidation(
        invalidation: StoredInvalidation,
        page: StoredDependencyPage,
        seeds: List<StoredDependent>,
    ): Boolean =
        database
            .inTransaction { transaction ->
                val current = transaction.record("stored_invalidation", invalidation.id.toString())
                if (current.isNone || current.isNull || current.string("cursor") != invalidation.cursor) return@inTransaction false
                // What ended since it was read took the followers of its rows with it.
                val followers = decodeSubscribers(transaction.text(current, "subscribers"))
                if (followers != invalidation.subscribers) return@inTransaction false
                for (binding in (page.bindings + seeds).distinctBy { it.key }) {
                    val admission = transaction.enqueue(binding, invalidation.id, led = invalidation.led)
                    if (admission == StoredAdmission.WAITING) {
                        return@inTransaction false
                    }
                }
                if (page.finished) {
                    transaction.delete("stored_invalidation", invalidation.id.toString())
                } else {
                    transaction
                        .query(
                            "UPDATE ONLY \$record SET cursor = \$cursor;",
                            mapOf("record" to RecordId("stored_invalidation", invalidation.id.toString()), "cursor" to page.cursor),
                        ).take(0)
                }
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    fun startScan(
        key: String,
        restart: Boolean = false,
    ): StoredScan = database.inTransaction { it.startScan(key, restart) }

    fun scans(
        limit: Int,
        foreground: Boolean? = null,
    ): List<StoredScan> =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            val parameters = mutableMapOf<String, Any?>("limit" to limit)
            if (foreground != null) parameters["priority"] = if (foreground) 1 else 0
            transaction
                .rows(
                    "SELECT * FROM stored_scan WHERE done = false" + (if (foreground == null) "" else " AND priority = \$priority") +
                        " ORDER BY priority DESC, turn, key LIMIT \$limit;",
                    parameters,
                ).map(::decodeScan)
        }

    fun advanceScan(
        scan: StoredScan,
        cursor: String?,
        seeds: List<StoredDependent>,
        finished: Boolean,
    ): Boolean =
        database
            .inTransaction { transaction ->
                val current = transaction.record("stored_scan", scan.key)
                if (current.isNone || current.string("token") != scan.token || current.string("cursor") != scan.cursor ||
                    current.boolean("done")
                ) {
                    return@inTransaction false
                }
                val earliest = transaction.record("stored_state", "sequence").long("number") ?: 0L
                for (seed in seeds) {
                    val admission = transaction.enqueue(seed.copy(before = emptyMap()), earliest)
                    if (admission == StoredAdmission.WAITING) {
                        transaction
                            .query(
                                "UPDATE ONLY \$record SET turn = \$turn, priority = 0;",
                                mapOf(
                                    "record" to RecordId("stored_scan", scan.key),
                                    "turn" to transaction.nextTurn(),
                                ),
                            ).take(0)
                        return@inTransaction true
                    }
                }
                transaction.put(
                    "stored_scan",
                    scan.key,
                    mapOf(
                        "key" to scan.key,
                        "token" to scan.token,
                        "outputs" to current.strings("outputs"),
                        "priority" to (current.long("priority") ?: 0L),
                        "cursor" to cursor,
                        "done" to finished,
                        "turn" to transaction.nextTurn(),
                    ),
                )
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    /** Coalescing changes the work token while retaining the first invalidation. */
    fun schedule(
        invalidation: Long,
        key: String,
        owners: Map<String, String>,
    ): Boolean =
        database
            .inTransaction { transaction ->
                val event = transaction.record("stored_invalidation", invalidation.toString())
                if (event.isNone || event.isNull) return@inTransaction false
                if (owners.any { (owner, lifetime) ->
                        transaction.lifetimeOf(owner) != lifetime
                    }
                ) {
                    return@inTransaction false
                }
                transaction.enqueue(StoredDependent(key, owners), invalidation) == StoredAdmission.ADMITTED
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    fun work(
        limit: Int,
        foreground: Boolean? = null,
    ): List<StoredWork> =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            val query =
                "SELECT * FROM stored_work" + (if (foreground == null) "" else " WHERE priority = \$priority") +
                    " ORDER BY priority DESC, turn, earliest, key LIMIT \$limit;"
            val parameters = mutableMapOf<String, Any?>("limit" to limit)
            if (foreground != null) parameters["priority"] = if (foreground) 1 else 0
            transaction.rows(query, parameters).map { row ->
                StoredWork(
                    checkNotNull(row.string("key")),
                    checkNotNull(row.string("token")),
                    decodeOwners(checkNotNull(row.string("owners"))),
                    checkNotNull(row.long("earliest")),
                    decodeRows(transaction.text(row, "before")),
                    decodeRows(transaction.text(row, "after")),
                    row.string("deadline")?.let(StoredDeadline::decode),
                    decodeTrail(checkNotNull(row.string("led"))),
                )
            }
        }

    /**
     * Schedules the work of at most [limit] deadlines of [subscriptions] that passed by [now], the earliest first, and
     * gives how many there were. Each is scheduled once, as a change of its own, so whoever was there by then is told.
     */
    fun admitDeadlines(
        subscriptions: Set<String>,
        now: Instant,
        limit: Int,
    ): Int =
        database
            .inTransaction { transaction ->
                require(limit > 0)
                val passed = transaction.passed(subscriptions, now, limit)
                for ((deadline, owners) in passed) {
                    transaction.enqueue(StoredDependent(deadline.key, owners), transaction.nextChange(), deadline, deadline.trail)
                    transaction.admitted(deadline)
                }
                passed.size
            }.also { if (it > 0) mutableUpdates.tryEmit(Unit) }

    /** What the rows at [addresses] wait for or waited for last. */
    fun deadlines(addresses: Collection<StoredAddress>): List<StoredDeadline> = database.inPreviewTransaction { it.deadlines(addresses) }

    /** How many moments each subscription that starts with [prefix] still has to run for, passed or not. */
    fun waiting(prefix: String): Map<String, Int> = database.inPreviewTransaction { it.waiting(prefix) }

    /** Starts no moment of a schedule outside [kept] while [block] runs. Only this realm knows, so a restart ends it. */
    suspend fun <T> holdSchedules(
        kept: Set<String>,
        block: suspend () -> T,
    ): T {
        startable = kept
        return try {
            block()
        } finally {
            startable = null
        }
    }

    /** Whether no schedule outside [kept] is running a moment, said at once and again after each change. */
    fun schedulesRest(kept: Set<String>): Flow<Boolean> =
        mutableUpdates.onSubscription { emit(Unit) }.map {
            (database.inPreviewTransaction { transaction -> transaction.running(CalendarSubscription.PREFIX) }.keys - kept).isEmpty()
        }

    /** The next moment of each of [subscriptions] that has one. */
    fun slots(subscriptions: Set<String>): Map<String, StoredSlot> = database.inPreviewTransaction { it.slots(subscriptions) }

    /**
     * Moves a schedule of [publication] on from what it [held] to [next], as one change, and starts the work of the moment
     * that [passed]. Nothing happens and it gives false when someone else moved it, another publication was selected, its
     * event is about to go ([holdSchedules]), or the work of an earlier moment is not done, so that it is still due once
     * that is.
     */
    fun advance(
        publication: String,
        held: StoredSlot?,
        next: StoredSlot,
        passed: Instant? = null,
    ): Boolean =
        database
            .inTransaction { transaction ->
                val subscription = next.deadline.subscription
                // Read inside the transaction, so whoever holds a schedule and then looks sees every moment that started.
                if (startable?.contains(subscription) == false) return@inTransaction false
                if (transaction.selectedPublication() != publication) return@inTransaction false
                if (transaction.slots(setOf(subscription))[subscription] != held) return@inTransaction false
                if (passed != null && transaction.busy(subscription)) return@inTransaction false
                val change = transaction.nextChange()
                transaction.replace(held, next.copy(deadline = next.deadline.copy(arm = change)))
                if (passed != null) {
                    val deadline = checkNotNull(held) { "Only a moment that was waited for can pass" }.deadline.copy(at = passed)
                    transaction.enqueue(StoredDependent(deadline.key, emptyMap()), change, deadline)
                }
                true
            }.also { if (it) mutableUpdates.tryEmit(Unit) }

    /** How many rows [declaration] has. */
    fun count(declaration: String): Long =
        database.inPreviewTransaction { transaction ->
            transaction
                .rows(
                    "SELECT count() AS number FROM stored_value WHERE declaration = \$declaration GROUP ALL;",
                    mapOf("declaration" to declaration),
                ).firstOrNull()
                ?.long("number") ?: 0L
        }

    fun attempt(work: StoredWork): Boolean =
        database.inTransaction { transaction ->
            if (transaction.record("stored_work", work.key).string("token") != work.token) return@inTransaction false
            transaction
                .query(
                    "UPDATE ONLY \$record SET turn = \$turn;",
                    mapOf(
                        "record" to RecordId("stored_work", work.key),
                        "turn" to transaction.nextTurn(),
                    ),
                ).take(0)
            true
        }

    /** Replaces dependencies even for an equal answer. An invalidated or obsolete run cannot clear newer work. */
    fun complete(
        work: StoredWork,
        evaluation: StoredEvaluation,
    ): Boolean {
        var outcome: StoredOutcome? = null
        return database
            .inTransaction { transaction ->
                if (!transaction.canComplete(work, evaluation)) return@inTransaction false
                val occurrence = work.occurrence
                val refusal = transaction.workRefusal(work, evaluation, occurrence)
                val refused = refusal != null
                if (refused && !occurrence) return@inTransaction false
                val admission = transaction.admitClaims(work.key, work.owners.keys, evaluation.production?.outputs.orEmpty())
                if (admission != StoredAdmission.ADMITTED) return@inTransaction admission == StoredAdmission.CONFLICT
                if (!refused) transaction.apply(evaluation, work.led)
                if (occurrence) {
                    outcome = transaction.settle(work, evaluation, refusal)
                    return@inTransaction true
                }
                evaluation.production?.let { transaction.production(work, it) }
                if (evaluation.production?.active == false) {
                    transaction.delete("stored_dependency", work.key)
                    transaction.delete("stored_work", work.key)
                    return@inTransaction true
                }
                transaction.put(
                    "stored_dependency",
                    work.key,
                    mapOf(
                        "key" to work.key,
                        "owners" to encodeOwners(work.owners),
                        "owner_keys" to work.owners.keys.toList(),
                        "exact" to evaluation.reads.map { it.encoded },
                        "publication" to evaluation.publication,
                        "executable" to evaluation.executable,
                        "evidence" to encodeEvidence(evaluation),
                        "observed_owner_keys" to (evaluation.owners.keys + evaluation.absentOwners).toList(),
                        "providers" to evaluation.providers.keys.toList(),
                        "absent_owners" to evaluation.absentOwners.toList(),
                        "queries" to evaluation.membership.keys.map { it.encoded },
                        "declarations" to
                            evaluation.membership.keys
                                .map { it.declaration }
                                .distinct(),
                    ),
                )
                transaction.delete("stored_work", work.key)
                true
            }.also {
                outcome?.let(mutableOutcomes::tryEmit)
                if (it) mutableUpdates.tryEmit(Unit)
            }
    }

    /** Ends the work of one occurrence, whether it wrote or was refused. Only its last refusal is kept. */
    private fun Transaction.settle(
        work: StoredWork,
        evaluation: StoredEvaluation,
        refusal: Refused?,
    ): StoredOutcome? {
        if (refusal == null) delete("stored_refusal", work.key) else keepRefusal(work, evaluation, refusal.message)
        delete("stored_dependency", work.key)
        delete("stored_work", work.key)
        return when (val event = evaluation.event) {
            null -> {
                null
            }

            is StoredEvent.ForPlayer -> {
                StoredOutcome(work.earliest, event, refusal?.message)
            }

            is StoredEvent.ForServer -> {
                wait(event, refusal)
                null
            }
        }
    }

    /** Keeps the start of [event] with the end of its work, so it is there once for each run, also when it was refused. */
    private fun Transaction.wait(
        event: StoredEvent.ForServer,
        refusal: Refused?,
    ) {
        val before = get(event.waits)
        val after = event.added(before, refusal?.message)
        put(event.waits, after, emptyList(), lastChange() + 1)
        journal(ChangedRows(mapOf(event.waits to after), mapOf(event.waits to before), emptyMap(), emptySet()))
    }

    /** A delayed occurrence may discover a recipient, but cannot borrow a lifetime begun after the event. */
    private fun Transaction.targetRefusal(
        work: StoredWork,
        evaluation: StoredEvaluation,
    ): Refused? =
        maintainedFailure(evaluation.changes.keys)
            ?: Refused("Owner lifetime began after the event").takeIf {
                (evaluation.changes.keys - evaluation.emptied).flatMap { it.owners }.any { owner ->
                    checkNotNull(record("stored_owner", owner).long("since")) > work.earliest
                }
            }
            ?: Refused("This would start a deadline that led to it again at once, without end")
                .takeIf { endless(evaluation, work.led, clock.instant()) }

    private fun Transaction.workRefusal(
        work: StoredWork,
        evaluation: StoredEvaluation,
        occurrence: Boolean,
    ): Refused? = evaluation.refusal ?: if (occurrence) targetRefusal(work, evaluation) else null

    /** Kept with the completion, so a refused occurrence never disappears without a reason. The oldest make room. */
    private fun Transaction.keepRefusal(
        work: StoredWork,
        evaluation: StoredEvaluation,
        reason: String,
    ) {
        val number = (record("stored_state", "refusal").long("number") ?: 0L) + 1
        put("stored_state", "refusal", mapOf("number" to number))
        put(
            "stored_refusal",
            work.key,
            mapOf(
                "key" to work.key,
                "owner_keys" to (work.owners.keys + evaluation.owners.keys + work.after.keys.flatMap { it.within }).toList(),
                "reason" to reason,
                "at" to clock.millis(),
                "number" to number,
            ),
        )
        query("DELETE stored_refusal WHERE number <= \$last;", mapOf("last" to number - keptRefusals)).take(0)
        // The reason can quote stored values, so it stays out of the log.
        storedLog.warning("Stored work ${work.key} was refused")
    }

    /** Those of [keys] whose work was refused. */
    fun refused(keys: Collection<String>): Set<String> =
        database.inPreviewTransaction { transaction ->
            transaction
                .rows("SELECT VALUE key FROM \$records;", mapOf("records" to keys.map { RecordId("stored_refusal", it) }))
                .mapTo(linkedSetOf()) { it.getString() }
        }

    /** The newest first. */
    fun refusals(limit: Int): List<StoredRefusal> =
        database.inPreviewTransaction { transaction ->
            require(limit > 0)
            transaction
                .rows("SELECT * FROM stored_refusal ORDER BY number DESC LIMIT \$limit;", mapOf("limit" to limit))
                .map { row ->
                    StoredRefusal(
                        checkNotNull(row.string("key")),
                        checkNotNull(row.string("reason")),
                        Instant.ofEpochMilli(checkNotNull(row.long("at"))),
                    )
                }
        }

    private fun Transaction.canComplete(
        work: StoredWork,
        evaluation: StoredEvaluation,
    ): Boolean {
        if (record("stored_work", work.key).string("token") != work.token) return false
        if (ownerFailure(evaluation) != null || !valid(evaluation)) return false
        return lifetimesHold(work.owners)
    }

    private fun Transaction.production(
        work: StoredWork,
        production: StoredProduction,
    ) {
        check(production.key == work.key) { "A maintained result must belong to its work" }
        val previous =
            rows("SELECT VALUE address FROM stored_production WHERE key = \$key;", mapOf("key" to work.key))
                .map { StoredAddress.decode(it.getString()) }
        (previous - production.outputs).forEach { delete("stored_production", it.encoded) }
    }

    /** Conflicts are binding failures. A retired executable's ownership is released by refresh. */
    private fun Transaction.admitClaims(
        key: String,
        owners: Set<String>,
        outputs: Set<StoredAddress>,
    ): StoredAdmission {
        for (address in outputs) {
            val existing = record("stored_production", address.encoded)
            if (existing.isNone || existing.isNull || existing.string("key") == key) continue
            if (existing.string("executable") != executableFingerprint()) return StoredAdmission.WAITING
            rejectBinding(key, owners, "Stored place ${address.encoded} is already maintained by ${existing.string("key")}")
            return StoredAdmission.CONFLICT
        }
        outputs.forEach { claim(key, owners, it) }
        delete("stored_binding_error", key)
        return StoredAdmission.ADMITTED
    }

    private fun Transaction.rejectBinding(
        key: String,
        owners: Set<String>,
        reason: String,
    ) {
        val prior = record("stored_binding_error", key).string("reason")
        put(
            "stored_binding_error",
            key,
            mapOf(
                "key" to key,
                "reason" to reason,
                "owner_keys" to owners.toList(),
                "owners" to encodeOwners(owners.associateWith { checkNotNull(lifetimeOf(it)) }),
                "executable" to executableFingerprint(),
            ),
        )
        delete("stored_work", key)
        if (prior != reason) storedLog.warning("Stored binding $key was rejected: $reason")
    }

    fun bindingError(key: String): String? = database.inPreviewTransaction { it.record("stored_binding_error", key).string("reason") }

    private fun Transaction.claim(
        key: String,
        owners: Set<String>,
        address: StoredAddress,
    ) {
        put(
            "stored_production",
            address.encoded,
            mapOf(
                "key" to key,
                "address" to address.encoded,
                "declaration" to address.declaration,
                "path" to address.path,
                "bindings" to address.bindings,
                "owner_keys" to owners.toList(),
                "executable" to executableFingerprint(),
            ),
        )
    }

    /** Foreground reads promote bounded batches; maintenance separately reserves background work and scans. */
    private fun Transaction.promote(pending: Set<StoredAddress>) {
        if (pending.isEmpty()) return
        val producers =
            rows(
                "SELECT VALUE key FROM \$records;",
                mapOf("records" to pending.take(DEMAND_BATCH).map { RecordId("stored_production", it.encoded) }),
            ).map { RecordId("stored_work", it.getString()) }
        if (producers.isNotEmpty()) query("UPDATE \$records SET priority = 1;", mapOf("records" to producers)).take(0)
        val declarations = pending.map { it.declaration }.distinct()
        val scans =
            rows(
                "SELECT VALUE id FROM stored_scan WHERE done = false AND outputs CONTAINSANY \$declarations " +
                    "AND priority = 0 ORDER BY turn, key LIMIT \$limit;",
                mapOf("declarations" to declarations, "limit" to DEMAND_BATCH),
            ).map { it.getRecordId() }
        if (scans.isNotEmpty()) query("UPDATE \$records SET priority = 1;", mapOf("records" to scans)).take(0)
    }

    private fun Transaction.pending(
        address: StoredAddress,
        visiting: Set<String>,
        known: MutableMap<StoredAddress, Boolean> = mutableMapOf(),
    ): Boolean {
        known[address]?.let { return it }
        return computePending(address, visiting, known).also { known[address] = it }
    }

    private fun Transaction.computePending(
        address: StoredAddress,
        visiting: Set<String>,
        known: MutableMap<StoredAddress, Boolean>,
    ): Boolean {
        val producer = record("stored_production", address.encoded)
        if (producer.isNone || producer.isNull) return unknownProduction(address.declaration)
        val key = checkNotNull(producer.string("key"))
        if (key in visiting) return true
        if (record("stored_binding_error", key).string("reason") != null) return true
        val work = record("stored_work", key)
        if (!work.isNone && !work.isNull) return true
        val evidence = currentEvidence(key) ?: return true
        val expected = marksOf(evidence.getValue("expected"))
        if (expected.any { (input, mark) -> get(input)?.mark() != mark || pending(input, visiting + key, known) }) return true
        return membershipOf(evidence.getValue("membership")).any { (query, expectedMembers) ->
            val members = queryRows(query).keys
            members != expectedMembers || pendingQuery(query, visiting + key, known).isNotEmpty()
        }
    }

    /** What the answer of [key] was made from, or null when it was made for what no longer is there. */
    private fun Transaction.currentEvidence(key: String): JsonObject? {
        val dependency = record("stored_dependency", key)
        if (dependency.isNone || dependency.isNull) return null
        if (dependency.string("publication") != selectedPublication()) return null
        if (dependency.string("executable") != executableFingerprint()) return null
        if (dependency.strings("absent_owners").any { lifetimeOf(it) != null }) return null
        return evidence(dependency).takeIf {
            lifetimesHold(ownersOf(it.getValue("lifetimes"))) && providersCurrent(ownersOf(it.getValue("providers")))
        }
    }

    /** Selection and journal writes precede scan scheduling. Absence is inconclusive across either gap. */
    private fun Transaction.unknownProduction(declaration: String): Boolean {
        val discovery = record("stored_discovery", declaration)
        val source = discovery.string("source") ?: return false
        if (discovery.string("publication") != selectedPublication()) return true
        return rows(
            "${ListLookup.InvalidationSources.asking("VALUE sequence")} LIMIT 1;",
            mapOf("sources" to listOf(source)),
        ).isNotEmpty() ||
            rows("$SCANNING;", mapOf("declaration" to declaration)).isNotEmpty()
    }

    private fun Transaction.pendingQuery(
        query: StoredQuery,
        visiting: Set<String>,
        known: MutableMap<StoredAddress, Boolean>,
    ): Set<StoredAddress> {
        val claimed =
            addressRecords(AddressTable.Productions, query)
                .map {
                    StoredAddress.decode(checkNotNull(it.string("address")))
                }.filter(query::matches)
        val candidates = queryRows(query).keys + claimed + StoredAddress(query.declaration, query.partial, query.path ?: "[]")
        return candidates.filter { pending(it, visiting, known) }.toSet()
    }

    private fun Transaction.providersCurrent(providers: Map<String, String>): Boolean =
        providers.all { (id, token) -> record("stored_provider", id).string("token") == token }

    private fun Transaction.maintainedFailure(addresses: Set<StoredAddress>): Refused? {
        if (addresses.isEmpty()) return null
        val claims = rows("SELECT * FROM \$records;", mapOf("records" to addresses.map { RecordId("stored_production", it.encoded) }))
        return if (claims.isEmpty()) null else Refused("Stored value is maintained by a rule")
    }

    private fun Transaction.lifetimesHold(owners: Map<String, String>): Boolean =
        owners.all { (owner, lifetime) -> lifetimeOf(owner) == lifetime }

    /** Why [evaluation] can never be stored. The end of an owner it only found makes it no longer [valid] instead. */
    private fun Transaction.ownerFailure(evaluation: StoredEvaluation): Refused? {
        if (!lifetimesHold(evaluation.owners.filterKeys(evaluation.submitted::contains))) return Refused("Owner lifetime ended")
        if (evaluation.expected.keys
                .flatMap { it.owners }
                .any { it !in evaluation.owners && it !in evaluation.absentOwners }
        ) {
            return Refused("Missing owner lifetime")
        }
        if (evaluation.changes.keys
                .flatMap { it.owners }
                .any { it in evaluation.absentOwners }
        ) {
            return Refused("Owner does not exist")
        }
        return null
    }

    private fun Transaction.startScan(
        key: String,
        restart: Boolean,
    ): StoredScan {
        val current = record("stored_scan", key)
        if (!restart && !current.isNone && !current.isNull) return decodeScan(current)
        val scan = StoredScan(key, UUID.randomUUID().toString(), null, false)
        put(
            "stored_scan",
            key,
            mapOf(
                "key" to key,
                "token" to scan.token,
                "done" to false,
                "turn" to nextTurn(),
                "priority" to 0L,
                "outputs" to emptyList<String>(),
            ),
        )
        return scan
    }

    private fun Transaction.nextTurn(): Long {
        val turn = (record("stored_state", "maintenance").long("number") ?: 0L) + 1
        put("stored_state", "maintenance", mapOf("number" to turn))
        return turn
    }

    private fun Transaction.enqueue(
        dependent: StoredDependent,
        invalidation: Long,
        deadline: StoredDeadline? = null,
        led: Set<String> = emptySet(),
    ): StoredAdmission {
        val (key, owners, outputs, after, before, asksWhatEnded) = dependent
        if (owners.any { (owner, lifetime) -> lifetimeOf(owner) != lifetime }) {
            return StoredAdmission.OBSOLETE
        }
        val admission = admitClaims(key, owners.keys, outputs)
        if (admission != StoredAdmission.ADMITTED) return admission
        val previous = record("stored_work", key)

        fun Value.earlier(field: String) = if (isNone || isNull) emptyMap() else decodeRows(text(this, field))
        val earliest = previous.long("earliest") ?: invalidation
        val lastAfter = previous.earlier("after") + after
        val firstBefore = before + previous.earlier("before")
        put(
            "stored_work",
            key,
            mapOf(
                "key" to key,
                "token" to UUID.randomUUID().toString(),
                "owners" to encodeOwners(owners),
                "owner_keys" to (owners.keys + after.keys.flatMap { it.within } + deadline?.address?.within.orEmpty()).toList(),
                "earliest" to minOf(earliest, invalidation),
                "carried" to minOf(earliest, invalidation).takeIf { asksWhatEnded || previous.long("carried") != null },
                "before" to encodeRows(firstBefore),
                "after" to encodeRows(lastAfter),
                "deadline" to deadline?.encoded,
                "subscription" to deadline?.subscription,
                "led" to encodeTrail(led),
                "priority" to (previous.long("priority") ?: 0L),
                "turn" to (previous.long("turn") ?: 0L),
            ),
        )
        return StoredAdmission.ADMITTED
    }

    /** Whether whatever [evaluation] found alive or gone still is, and whatever can refuse what it ends is still the same. */
    private fun Transaction.endingsHold(evaluation: StoredEvaluation): Boolean =
        lifetimesHold(evaluation.owners) &&
            evaluation.absentOwners.none { lifetimeOf(it) != null } &&
            evaluation.ended.all { guards(it.finds, it.guarded) == it.guards } &&
            evaluation.carried.all { endedSince(it.change, it.finds) == it.gone }

    private fun Transaction.valid(evaluation: StoredEvaluation): Boolean {
        if (evaluation.executable != executableFingerprint()) return false
        if (evaluation.pending.isNotEmpty() || evaluation.pendingProvider) return false
        if (!providersCurrent(evaluation.providers)) return false
        check(evaluation.expected.keys.containsAll(evaluation.changes.keys)) { "Every mutation must validate its target" }
        if (selectedPublication() != evaluation.publication) return false
        if (!endingsHold(evaluation)) return false
        val readiness = mutableMapOf<StoredAddress, Boolean>()
        if (evaluation.reads.any { pending(it, emptySet(), readiness) }) return false
        if (evaluation.membership.keys.any { pendingQuery(it, emptySet(), readiness).isNotEmpty() }) return false
        val current = stored(evaluation.expected.keys).present()
        return evaluation.expected.all { (address, expected) -> current[address] == expected } &&
            evaluation.membership.all { (query, expected) -> queryRows(query).keys == expected }
    }

    /** Writes what [evaluation] decided, to which the deadlines of [led] led at once. */
    private fun Transaction.apply(
        evaluation: StoredEvaluation,
        led: Set<String> = emptySet(),
    ) {
        val last = lastChange()
        val taken = take(evaluation.ended)
        val different = evaluation.changes.filter { (address, next) -> address in taken || evaluation.expected[address] != next }
        journalEmptied(different.keys, evaluation, led)
        different.forEach { (address, value) ->
            if (value == null) {
                delete("stored_value", address.encoded)
            } else {
                put(address, value, evaluation.mentions[address].orEmpty(), last + 1)
            }
        }
        val changes = taken.mapValues { null } + different
        val change =
            if (changes.isEmpty()) {
                lazy { nextChange() }
            } else {
                val followers =
                    evaluation.followed.mapNotNull { (address, following) ->
                        following.takeIf { it.rows.any(different::containsKey) }?.started()?.let { address to it }
                    }
                val before = taken + different.keys.associateWith(evaluation::before)
                lazyOf(journal(ChangedRows(changes, before, followers.toMap(), led)))
            }
        if (evaluation.ended.isNotEmpty()) empty(evaluation.ended.flatMapTo(linkedSetOf()) { it.finds }, last)
        arm(evaluation, led, clock.instant()) { change.value }
    }

    private fun Transaction.lastChange(): Long = record("stored_state", "sequence").long("number") ?: 0L

    private fun Transaction.nextChange(): Long {
        val change = lastChange() + 1
        put("stored_state", "sequence", mapOf("number" to change))
        return change
    }

    /** Gives the number of the change. */
    private fun Transaction.journal(
        rows: ChangedRows,
        population: Set<String> = emptySet(),
        lifetimes: Map<String, String>? = null,
        providers: Set<String> = emptySet(),
    ): Long {
        val captured =
            lifetimes ?: (rows.changes.keys.flatMap { it.owners } + population)
                .distinct()
                .mapNotNull { owner ->
                    lifetimeOf(owner)?.let { owner to it }
                }.toMap()
        val sequence = nextChange()
        // Whoever this wakes reads through a transaction of its own, which waits until this one is over.
        revisions.update { it + rows.changes.keys.associate { row -> row.declaration to (it[row.declaration] ?: 0L) + 1 } }
        put(
            "stored_invalidation",
            sequence.toString(),
            mapOf(
                "sequence" to sequence,
                "changes" to encodeChanges(rows.changes.keys.associateWith { saidOf(it, rows) }),
                "population" to population.toList(),
                "sources" to
                    buildSet {
                        if (population.isNotEmpty()) add("population")
                        rows.changes.keys.forEach { add(it.declaration) }
                    }.toList(),
                "lifetimes" to StoredText(encodeOwners(captured)),
                "providers" to providers.toList(),
                "subscribers" to encodeSubscribers(rows.subscribers),
                "led" to encodeTrail(rows.led),
            ),
        )
        return sequence
    }

    private fun saidOf(
        address: StoredAddress,
        rows: ChangedRows,
    ): StoredChange =
        if (address in rows.subscribers || told?.contains(address.declaration) != false) {
            StoredChange.Told(rows.before[address], rows.changes[address])
        } else {
            StoredChange.Moved
        }
}

private fun Transaction.get(address: StoredAddress): JsonElement? = stored(setOf(address)).singleOrNull()?.value

private fun Transaction.stored(addresses: Set<StoredAddress>): List<StoredRow> =
    if (addresses.isEmpty()) {
        emptyList()
    } else {
        read(rows("SELECT * FROM \$records;", mapOf("records" to addresses.map { RecordId("stored_value", it.encoded) })))
    }

/** What each of these holds, without those of which nothing is left. */
private fun List<StoredRow>.present(): Map<StoredAddress, JsonElement> =
    buildMap { for (row in this@present) row.value?.let { put(row.address, it) } }

private fun Transaction.put(
    address: StoredAddress,
    value: JsonElement,
    mentions: List<Mention>,
    at: Long,
) = put(
    "stored_value",
    address.encoded,
    mapOf(
        "address" to address.encoded,
        "declaration" to address.declaration,
        "path" to address.path,
        "owners" to address.within.toList(),
        "bindings" to address.bindings + holdingBinding(value),
        "value" to StoredText(value.packed().toString()),
        "mentions" to mentions.flatMapTo(linkedSetOf()) { it.foundBy }.toList(),
        "mentioned" to StoredText(encodeMentions(mentions)),
        "at" to at,
    ),
)

/** Where the rows of a [table] are kept that have an address, and the [index] that finds them by it. */
internal enum class AddressTable(
    val table: String,
    val index: String,
) {
    Values("stored_value", "stored_bindings"),
    Productions("stored_production", "stored_production_query"),
}

private fun Transaction.addressRecords(
    from: AddressTable,
    query: StoredQuery,
    holding: List<String> = emptyList(),
): List<Value> {
    val bindings = query.bindings + holding
    // A value is found by fewer rows than a key is, so it comes first when there is one.
    val parameters =
        mapOf(
            "declaration" to query.declaration,
            "first" to bindings.lastOrNull(),
            "bindings" to bindings,
            "path" to query.path,
        )
    return rows(from.asking(bindings.isNotEmpty(), query.path != null) + ";", parameters.filterValues { it != null })
}

/** Asks for a scan that is not done and may still give rows of a declaration. */
internal const val SCANNING =
    "SELECT VALUE key FROM stored_scan WITH INDEX stored_scan_outputs WHERE done = false AND outputs CONTAINS \$declaration LIMIT 1"

/**
 * Asks for the rows of this table with one declaration and, when it is [bound], with every binding. The database looks up
 * one item of a list in an index, never all of them together, so the first is asked for on its own.
 */
internal fun AddressTable.asking(
    bound: Boolean,
    path: Boolean,
): String =
    "SELECT * FROM $table" + (if (bound) " WITH INDEX $index" else "") + " WHERE declaration = \$declaration" +
        (if (bound) " AND bindings CONTAINS \$first AND bindings CONTAINSALL \$bindings" else "") +
        (if (path) " AND path = \$path" else "")

private fun Transaction.queryRows(query: StoredQuery): Map<StoredAddress, JsonElement> =
    read(addressRecords(AddressTable.Values, query, listOfNotNull(query.holding?.let(::holdingBinding))))
        .present()
        .filter { (address, value) -> query.finds(address, value) }

/** What finds the rows that hold exactly [value], beside what their keys are found by. It has one length, however long that is. */
private fun holdingBinding(value: JsonElement): String = "=${value.mark()}"

private fun Transaction.decision(submission: StoredSubmission): Attempt? {
    val row = record("stored_decision", submission.encoded)
    if (row.isNone || row.isNull) return null
    row.string("reason")?.let { return Refused(it) }
    val kept = row.string("kept") ?: return Committed
    return Kept(Json.decodeFromString<Map<String, String>>(kept).mapValues { PortableValue.serializer.fromJsonCode(it.value) })
}

private fun Attempt.fields(): Map<String, Any?> =
    mapOf(
        "reason" to (this as? Refused)?.message,
        "kept" to (this as? Kept)?.values?.mapValues { PortableValue.serializer.toJsonCode(it.value) }?.let(Json::encodeToString),
    )

private fun Transaction.lifetimeOf(owner: String): String? = record("stored_owner", owner).string("lifetime")

private fun Transaction.selectedPublication(): String? = record("stored_state", "publication").string("value")

private fun Transaction.executableFingerprint(): String? = record("stored_state", "executable").string("value")

internal fun Transaction.record(
    table: String,
    key: String,
): Value =
    query(
        "SELECT * FROM ONLY \$record;",
        mapOf("record" to RecordId(table, key)),
    ).take(0)

internal fun Transaction.put(
    table: String,
    key: String,
    fields: Map<String, Any?>,
) {
    query(
        "UPSERT ONLY \$record CONTENT \$fields;",
        mapOf(
            "record" to RecordId(table, key),
            "fields" to fields.filterValues { it != null }.mapValues { (_, value) -> if (value is StoredText) held(value) else value },
        ),
    ).take(0)
}

internal fun Transaction.delete(
    table: String,
    key: String,
) {
    query("DELETE ONLY \$record;", mapOf("record" to RecordId(table, key))).take(0)
}

internal fun Transaction.rows(
    query: String,
    parameters: Map<String, Any?> = emptyMap(),
): List<Value> = query(query, parameters).take(0).getArray().toList()

internal fun Value.string(field: String): String? =
    if (isNone ||
        isNull
    ) {
        null
    } else {
        getObject().get(field).let { if (it.isNone || it.isNull) null else it.getString() }
    }

internal fun Value.long(field: String): Long? =
    if (isNone ||
        isNull
    ) {
        null
    } else {
        getObject().get(field).let { if (it.isNone || it.isNull) null else it.getLong() }
    }

internal fun Value.boolean(field: String): Boolean = getObject().get(field).getBoolean()

private fun decodeScan(row: Value) =
    StoredScan(checkNotNull(row.string("key")), checkNotNull(row.string("token")), row.string("cursor"), row.boolean("done"))

internal fun Value.strings(field: String): List<String> {
    if (isNone || isNull) return emptyList()
    val value = getObject().get(field)
    return if (value.isNone || value.isNull) emptyList() else value.getArray().map { it.getString() }
}

internal fun encodeOwners(owners: Map<String, String>) = ownersJson(owners).toString()

internal fun decodeOwners(encoded: String) = ownersOf(Json.parseToJsonElement(encoded))

private fun ownersJson(owners: Map<String, String>) = JsonObject(owners.mapValues { JsonPrimitive(it.value) })

private fun ownersOf(json: JsonElement) = json.jsonObject.mapValues { it.value.jsonPrimitive.content }

/**
 * What [evaluation] was made from and gave, to tell later whether it still holds. It grows with everything it read, so it
 * is one text beside its dependency, whose own fields are only what finds it.
 */
private fun encodeEvidence(evaluation: StoredEvaluation) =
    StoredText(
        JsonObject(
            mapOf(
                "expected" to marksJson(evaluation.expected.filterKeys { it in evaluation.reads }),
                "direct_expected" to marksJson(evaluation.expected.filterKeys { it in evaluation.directReads }),
                "membership" to membershipJson(evaluation.membership),
                "direct_membership" to membershipJson(evaluation.membership.filterKeys { it in evaluation.directMembership }),
                "fields" to JsonArray(evaluation.fields.map { it.json() }),
                "answers" to rowsJson(evaluation.changes.filterKeys { it in evaluation.production?.outputs.orEmpty() }),
                "lifetimes" to ownersJson(evaluation.owners),
                "providers" to ownersJson(evaluation.providers),
            ),
        ).toString(),
    )

private fun Transaction.evidence(dependency: Value): JsonObject = Json.parseToJsonElement(text(dependency, "evidence")).jsonObject

private fun encodeSubscribers(subscribers: Map<StoredAddress, StoredSubscription>) =
    JsonObject(
        subscribers.entries.associate { (address, subscription) ->
            address.encoded to
                JsonObject(
                    mapOf(
                        "entries" to JsonArray(subscription.entries.map { it.json() }),
                        "before" to rowsJson(subscription.before),
                        "after" to rowsJson(subscription.after),
                    ),
                )
        },
    ).let { StoredText(it.toString()) }

private fun decodeSubscribers(encoded: String) =
    Json.parseToJsonElement(encoded).jsonObject.entries.associate { (address, encoded) ->
        val subscription = encoded.jsonObject
        StoredAddress.decode(address) to
            StoredSubscription(
                subscription.getValue("entries").jsonArray.map { it.copy() },
                rowsOf(subscription.getValue("before")),
                rowsOf(subscription.getValue("after")),
            )
    }

private fun encodeRows(rows: Map<StoredAddress, JsonElement?>) = StoredText(rowsJson(rows).toString())

private fun decodeRows(encoded: String) = rowsOf(Json.parseToJsonElement(encoded))

private fun rowsJson(rows: Map<StoredAddress, JsonElement?>) = JsonObject(rows.entries.associate { it.key.encoded to rowJson(it.value) })

private fun rowsOf(json: JsonElement) = json.jsonObject.entries.associate { StoredAddress.decode(it.key) to rowOf(it.value) }

private fun rowJson(row: JsonElement?): JsonElement = row?.packed() ?: JsonNull

private fun rowOf(json: JsonElement): JsonElement? = if (json == JsonNull) null else json.unpacked()

/** A row that only moved has no values, and one that is told has what it was and what it became. */
private fun encodeChanges(changes: Map<StoredAddress, StoredChange>) =
    JsonObject(
        changes.entries.associate { (address, change) ->
            address.encoded to
                when (change) {
                    StoredChange.Moved -> JsonArray(emptyList())
                    is StoredChange.Told -> JsonArray(listOf(rowJson(change.before), rowJson(change.after)))
                }
        },
    ).let { StoredText(it.toString()) }

private fun decodeChanges(encoded: String): Map<StoredAddress, StoredChange> =
    Json.parseToJsonElement(encoded).jsonObject.entries.associate { (address, said) ->
        StoredAddress.decode(address) to
            if (said.jsonArray.isEmpty()) {
                StoredChange.Moved
            } else {
                said.jsonArray.let { (before, after) -> StoredChange.Told(rowOf(before), rowOf(after)) }
            }
    }

/** What each row held, as no more than what tells it from another value. */
private fun marksJson(rows: Map<StoredAddress, JsonElement?>) =
    JsonObject(rows.entries.associate { (address, row) -> address.encoded to JsonPrimitive(row?.mark()) })

private fun marksOf(json: JsonElement): Map<StoredAddress, String?> =
    json.jsonObject.entries.associate { (address, mark) ->
        StoredAddress.decode(address) to mark.jsonPrimitive.contentOrNull
    }

/** Publication selection and the value against which concurrent writes validate share one transaction. */
internal fun Transaction.selectStoredPublication(
    id: String,
    now: Instant,
) {
    if (selectedPublication() == id) return
    put("stored_state", "publication", mapOf("value" to id, "number" to now.toEpochMilli()))
}

private fun membershipJson(membership: Map<StoredQuery, Set<StoredAddress>>) =
    JsonArray(
        membership.map { (query, addresses) ->
            JsonArray(
                listOf(
                    JsonPrimitive(query.encoded),
                    JsonArray(
                        addresses.map {
                            JsonPrimitive(it.encoded)
                        },
                    ),
                ),
            )
        },
    )

private fun membershipOf(json: JsonElement) =
    json.jsonArray.associate { row ->
        val parts = row.jsonArray
        StoredQuery.decode(parts[0].jsonPrimitive.content) to
            parts[1].jsonArray.map { StoredAddress.decode(it.jsonPrimitive.content) }.toSet()
    }
