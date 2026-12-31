package com.typewritermc.realm.storage

import com.surrealdb.RecordId
import com.surrealdb.Transaction
import com.surrealdb.Value
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import java.time.Instant
import java.time.temporal.ChronoUnit

private const val TABLE = "stored_deadline"

/**
 * A moment [subscription] waits for on behalf of the row at [address]. [arm] is the change that asked for it, so asking
 * again for the same moment after it was cancelled is another deadline.
 */
internal data class StoredDeadline(
    val subscription: String,
    val address: StoredAddress,
    val arm: Long,
    val at: Instant,
    /** The deadlines that led to this one at once, so without anything having waited for its time since. */
    val led: Set<String> = emptySet(),
) {
    /** The key of its work, which starts with its subscription. */
    val key: String get() = "$subscription:" + JsonArray(listOf(JsonPrimitive(address.encoded), JsonPrimitive(arm)))

    /** The deadlines that led to its work: those that led to it, and itself. */
    val trail: Set<String> get() = led + place(subscription, address)

    val encoded: String get() =
        JsonArray(
            listOf(
                JsonPrimitive(subscription),
                JsonPrimitive(address.encoded),
                JsonPrimitive(arm),
                JsonPrimitive(at.toEpochMilli()),
                JsonPrimitive(encodeTrail(led)),
            ),
        ).toString()

    companion object {
        fun decode(encoded: String): StoredDeadline {
            val parts = Json.parseToJsonElement(encoded).jsonArray.map { it.jsonPrimitive }
            return StoredDeadline(
                parts[0].content,
                StoredAddress.decode(parts[1].content),
                parts[2].long,
                Instant.ofEpochMilli(parts[3].long),
                decodeTrail(parts[4].content),
            )
        }
    }
}

private fun place(
    subscription: String,
    address: StoredAddress,
) = JsonArray(listOf(JsonPrimitive(subscription), JsonPrimitive(address.encoded))).toString()

internal fun encodeTrail(trail: Set<String>) = JsonArray(trail.map(::JsonPrimitive)).toString()

internal fun decodeTrail(encoded: String): Set<String> =
    Json.parseToJsonElement(encoded).jsonArray.mapTo(linkedSetOf()) { it.jsonPrimitive.content }

/** What an evaluation makes [subscription] wait for at [address] instead of what it [held]. */
private class Moved(
    val subscription: String,
    val address: StoredAddress,
    val held: StoredDeadline?,
    val at: Instant?,
    /** The moments this value already ran for, which are none for a value that is saved anew. */
    val ran: Set<Instant>,
)

/** What [evaluation] changes about who waits. One whose moment stays the same is kept as it is, also once it passed. */
private fun Transaction.moved(evaluation: StoredEvaluation): List<Moved> =
    evaluation.deadlines.flatMap { (address, moments) ->
        val held = held(address)
        moments
            .map { (subscription, at) ->
                val before = held[subscription]
                val ran = if (address in evaluation.changes) emptySet() else before?.ran.orEmpty()
                Moved(subscription, address, before?.deadline, at?.truncatedTo(ChronoUnit.MILLIS), ran)
            }.filter { it.held?.at != it.at }
    }

/** A deadline with the moments its value [ran] for, with overrides that made it another one in between. */
private class Held(
    val deadline: StoredDeadline,
    val ran: Set<Instant>,
)

private fun Transaction.held(address: StoredAddress): Map<String, Held> =
    rows("SELECT * FROM $TABLE WHERE address = \$address;", mapOf("address" to address.encoded)).associate { row ->
        val deadline = row.deadline()
        val before = row.strings("ran").mapTo(linkedSetOf()) { Instant.ofEpochMilli(it.toLong()) }
        deadline.subscription to Held(deadline, if (row.boolean("armed")) before else before + deadline.at)
    }

/**
 * Brings the deadlines [evaluation] is about to what it found, as part of the change that [change] gives the number of.
 * One that goes takes its waiting work with it, so work that is already running can no longer settle. A new one that has
 * passed by [now] remembers the deadlines that [led] to it. An override can make a value say another moment for a while.
 * The one it said before then comes back without running again.
 */
internal fun Transaction.arm(
    evaluation: StoredEvaluation,
    led: Set<String>,
    now: Instant,
    change: () -> Long,
) {
    for (moved in moved(evaluation)) {
        moved.held?.let(::disarm)
        // Without a moment to wait for, one that ran is all there is to remember.
        val at = moved.at ?: moved.ran.maxOrNull() ?: continue
        val deadline = StoredDeadline(moved.subscription, moved.address, change(), at, if (at > now) emptySet() else led)
        wait(deadline, evaluation.owners.filterKeys(deadline.address.owners::contains), ran = moved.ran)
    }
}

private fun Transaction.wait(
    deadline: StoredDeadline,
    owners: Map<String, String> = emptyMap(),
    schedule: String? = null,
    ran: Set<Instant> = emptySet(),
) = put(
    TABLE,
    deadline.key,
    mapOf(
        "deadline" to deadline.encoded,
        "subscription" to deadline.subscription,
        "address" to deadline.address.encoded,
        "at" to deadline.at.toEpochMilli(),
        "armed" to (deadline.at !in ran),
        "ran" to ran.map { it.toEpochMilli().toString() },
        "schedule" to schedule,
        "owners" to encodeOwners(owners),
        "owner_keys" to deadline.address.within.toList(),
    ),
)

/**
 * Whether [evaluation] writes a value that starts a deadline of [led] again for a moment that has passed by [now]. Every
 * round would lead to the next at once, whichever moments it takes. A deadline that moved only because its event was
 * published again has not run yet, so it repeats nothing.
 */
internal fun Transaction.endless(
    evaluation: StoredEvaluation,
    led: Set<String>,
    now: Instant,
): Boolean =
    led.isNotEmpty() &&
        moved(evaluation).any { moved ->
            moved.at != null &&
                moved.at <= now &&
                moved.address in evaluation.changes &&
                place(moved.subscription, moved.address) in led
        }

private fun Transaction.disarm(deadline: StoredDeadline) {
    for (table in listOf(TABLE, "stored_work", "stored_refusal")) delete(table, deadline.key)
}

/** Those with a lifetime in [lifetimes] have that one from now on, in what the rows at [addresses] wait for. */
internal fun Transaction.renewDeadlines(
    addresses: Collection<StoredAddress>,
    lifetimes: Map<String, String>,
) {
    if (addresses.isEmpty()) return
    for (row in rows("SELECT * FROM $TABLE WHERE address IN \$addresses;", mapOf("addresses" to addresses.map { it.encoded }))) {
        val owners = decodeOwners(checkNotNull(row.string("owners"))).mapValues { (owner, held) -> lifetimes[owner] ?: held }
        val renewed = mapOf("record" to RecordId(TABLE, row.deadline().key), "owners" to encodeOwners(owners))
        query("UPDATE ONLY \$record SET owners = \$owners;", renewed).take(0)
    }
}

/** What the rows at [addresses] wait for or waited for last. */
internal fun Transaction.deadlines(addresses: Collection<StoredAddress>): List<StoredDeadline> =
    rows("SELECT * FROM $TABLE WHERE address IN \$addresses;", mapOf("addresses" to addresses.map { it.encoded })).map(Value::deadline)

/** The deadlines of [subscriptions] that passed by [now] and were not admitted before, with the owners they had. */
internal fun Transaction.passed(
    subscriptions: Set<String>,
    now: Instant,
    limit: Int,
): List<Pair<StoredDeadline, Map<String, String>>> =
    rows(
        "SELECT * FROM $TABLE WHERE armed = true AND at <= \$now AND subscription IN \$subscriptions ORDER BY at LIMIT \$limit;",
        mapOf("now" to now.toEpochMilli(), "subscriptions" to subscriptions.toList(), "limit" to limit),
    ).map { it.deadline() to decodeOwners(checkNotNull(it.string("owners"))) }

/** Its moment is used up. It stays as long as its row asks for that same moment, so nothing admits it again. */
internal fun Transaction.admitted(deadline: StoredDeadline) {
    query("UPDATE ONLY \$record SET armed = false;", mapOf("record" to RecordId(TABLE, deadline.key))).take(0)
}

/** How many moments each subscription that starts with [prefix] still has to run for, passed or not. */
internal fun Transaction.waiting(prefix: String): Map<String, Int> {
    val armed =
        rows(
            "SELECT VALUE subscription FROM $TABLE WHERE armed = true AND string::starts_with(subscription, \$prefix);",
            mapOf("prefix" to prefix),
        ).map { it.getString() }
    val running = running(prefix)
    return armed.groupingBy { it }.eachCountTo(running.toMutableMap())
}

/** How many moments each subscription that starts with [prefix] is running for now. */
internal fun Transaction.running(prefix: String): Map<String, Int> =
    rows(
        "SELECT VALUE subscription FROM stored_work WHERE subscription != NONE AND string::starts_with(subscription, \$prefix);",
        mapOf("prefix" to prefix),
    ).groupingBy { it.getString() }.eachCount()

/** Forgets what every subscription that starts with [prefix] and is not in [kept] waited for and was running for. */
internal fun Transaction.forgetDeadlines(
    prefix: String,
    kept: Set<String>,
) {
    for (table in listOf(TABLE, "stored_work")) {
        query(
            "DELETE $table WHERE subscription != NONE AND string::starts_with(subscription, \$prefix) AND subscription NOT IN \$kept;",
            mapOf("prefix" to prefix, "kept" to kept.toList()),
        ).take(0)
    }
}

/** The next moment of a [schedule] that a publication gave its subscription. */
internal data class StoredSlot(
    val deadline: StoredDeadline,
    val schedule: String,
)

/** The next moment of each of [subscriptions] that has one. */
internal fun Transaction.slots(subscriptions: Set<String>): Map<String, StoredSlot> =
    rows(
        "SELECT * FROM $TABLE WHERE subscription IN \$subscriptions AND schedule != NONE;",
        mapOf("subscriptions" to subscriptions.toList()),
    ).map { StoredSlot(it.deadline(), checkNotNull(it.string("schedule"))) }
        .associateBy { it.deadline.subscription }

/** Whether the work of an earlier moment of [subscription] is not done yet. */
internal fun Transaction.busy(subscription: String): Boolean =
    rows(
        "SELECT VALUE id FROM stored_work WHERE subscription = \$subscription LIMIT 1;",
        mapOf("subscription" to subscription),
    ).isNotEmpty()

/** Makes a schedule wait for [next] instead of what it [held]. The work of an earlier moment stays. */
internal fun Transaction.replace(
    held: StoredSlot?,
    next: StoredSlot,
) {
    held?.let { delete(TABLE, it.deadline.key) }
    wait(next.deadline, schedule = next.schedule)
}

private fun Value.deadline() = StoredDeadline.decode(checkNotNull(string("deadline")))
