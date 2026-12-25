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

private const val TABLE = "stored_deadline"

/**
 * A moment [subscription] waits for on behalf of the row at [address]. [arm] is the commit that asked for it, so asking
 * again for the same moment after it was cancelled is another deadline.
 */
internal data class StoredDeadline(
    val subscription: String,
    val address: StoredAddress,
    val arm: Long,
    val at: Instant,
) {
    /** The key of its work, which starts with its subscription. */
    val key: String get() = "$subscription:" + JsonArray(listOf(JsonPrimitive(address.encoded), JsonPrimitive(arm)))

    val encoded: String get() =
        JsonArray(
            listOf(JsonPrimitive(subscription), JsonPrimitive(address.encoded), JsonPrimitive(arm), JsonPrimitive(at.toEpochMilli())),
        ).toString()

    companion object {
        fun decode(encoded: String): StoredDeadline {
            val parts = Json.parseToJsonElement(encoded).jsonArray.map { it.jsonPrimitive }
            return StoredDeadline(
                parts[0].content,
                StoredAddress.decode(parts[1].content),
                parts[2].long,
                Instant.ofEpochMilli(parts[3].long),
            )
        }
    }
}

/**
 * Brings the deadlines of the [changed] rows to what [evaluation] found, as part of the commit numbered [commit]. A
 * deadline whose moment stays the same is kept, also once it passed. One that goes takes its waiting work with it, so
 * work that is already running can no longer settle.
 */
internal fun Transaction.arm(
    evaluation: StoredEvaluation,
    changed: Set<StoredAddress>,
    commit: Long,
) {
    for ((address, moments) in evaluation.deadlines) {
        if (address !in changed) continue
        val (kept, gone) = deadlines(address).partition { moments[it.subscription]?.toEpochMilli() == it.at.toEpochMilli() }
        gone.forEach(::disarm)
        for ((subscription, at) in moments - kept.map { it.subscription }.toSet()) {
            val deadline = StoredDeadline(subscription, address, commit, at)
            put(
                TABLE,
                deadline.key,
                mapOf(
                    "deadline" to deadline.encoded,
                    "subscription" to subscription,
                    "address" to address.encoded,
                    "at" to at.toEpochMilli(),
                    "armed" to true,
                    "owners" to encodeOwners(evaluation.owners.filterKeys(address.owners::contains)),
                    "owner_keys" to address.owners.toList(),
                ),
            )
        }
    }
}

private fun Transaction.disarm(deadline: StoredDeadline) {
    for (table in listOf(TABLE, "stored_work", "stored_refusal")) delete(table, deadline.key)
}

private fun Transaction.deadlines(address: StoredAddress): List<StoredDeadline> =
    rows("SELECT * FROM $TABLE WHERE address = \$address;", mapOf("address" to address.encoded)).map(Value::deadline)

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

private fun Value.deadline() = StoredDeadline.decode(checkNotNull(string("deadline")))
