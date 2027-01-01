package com.typewritermc.realm.storage

import com.surrealdb.RecordId
import com.surrealdb.Transaction
import com.surrealdb.Value
import com.typewritermc.formula.chain.ownField
import com.typewritermc.formula.execution.Mention
import com.typewritermc.formula.execution.without
import com.typewritermc.stored.mentionOfResting
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath

// A party can end while a hundred thousand rows point to it. The change that ends it empties as many as it can, and says
// here what ended. From then on every other row that points to it reads as empty, and it is cleaned up in parts.

private const val TABLE = "stored_ended"

/** What a change ends: the thing [identity], whose own row is [row]. */
internal data class StoredEnding(
    val identity: String,
    val row: StoredAddress,
    /** The declarations whose rows can refuse to be emptied, so the change that ends it empties all of those itself. */
    val guarded: Set<String>,
    /** The rows of those that pointed to it when the change was evaluated. */
    val guards: Set<StoredAddress>,
) {
    /** What finds the rows that point to it, or to something that rests on it. */
    val finds: Set<String> get() = mentionsOf(identity)
}

/** What finds the rows that point to [identity], or to something that rests on it. */
internal fun mentionsOf(identity: String): Set<String> = setOf(identity, mentionOfResting(identity))

/** One stored row as it reads now. */
internal class StoredRow(
    val address: StoredAddress,
    /** Its value without everything that ended, or null when nothing is left of it. */
    val value: JsonElement?,
    /** What that value points to. */
    val mentions: List<Mention>,
    /** Whether more is stored than it reads, because it was not cleaned up yet. */
    val outdated: Boolean,
    /** The fields that lost something since it was stored, when it holds those. */
    val emptied: Set<String> = emptySet(),
)

/** What the [records] of stored rows read as. Every read of a stored value goes through here. */
internal fun Transaction.read(records: List<Value>): List<StoredRow> {
    val ended = if (records.any { it.strings("mentions").isNotEmpty() }) ended() else emptyMap()
    val (values, mentioned) = listOf("value", "mentioned").map { texts(records, it) }
    return records.mapIndexed { index, record ->
        val address = StoredAddress.decode(checkNotNull(record.string("address")))
        val stored = Json.parseToJsonElement(values[index]).unpacked()
        val written = checkNotNull(record.long("at"))
        val gone = record.strings("mentions").filterTo(hashSetOf()) { find -> ended[find]?.let { written <= it } == true }
        val mentions = decodeMentions(mentioned[index])
        if (gone.isEmpty()) return@mapIndexed StoredRow(address, stored, mentions, outdated = false)
        val left = DataValue.serializer.fromJson(stored).without(mentions, gone)
        StoredRow(
            address,
            left?.let(DataValue.serializer::toJson),
            mentions.filter { mention -> mention.foundBy.none(gone::contains) },
            outdated = true,
            emptied = mentions.filter { mention -> mention.foundBy.any(gone::contains) }.mapNotNullTo(linkedSetOf()) { it.at.ownField },
        )
    }
}

/** The last change that each of these could still be pointed to in, by what finds it. */
private fun Transaction.ended(): Map<String, Long> =
    rows("SELECT * FROM $TABLE;").associate { checkNotNull(it.string("mention")) to checkNotNull(it.long("at")) }

/**
 * Makes every row that one of [finds] finds, and that was written up to the change numbered [at], read as empty from now
 * on. Gives the declarations of those rows.
 */
internal fun Transaction.endMentions(
    finds: Set<String>,
    at: Long,
): Set<String> {
    val waits = carriedSince(at)
    return finds.flatMapTo(linkedSetOf()) { find ->
        val left =
            rows(
                "SELECT VALUE declaration FROM stored_value WHERE mentions CONTAINS \$mention AND at <= \$at GROUP BY declaration;",
                mapOf("mention" to find, "at" to at),
            ).map { it.getString() }
        if (left.isNotEmpty() || waits) put(TABLE, find, mapOf("mention" to find, "at" to at))
        left
    }
}

/** Those of [finds] that find something which ended since the change numbered [change] was made. */
internal fun Transaction.endedSince(
    change: Long,
    finds: Set<String>,
): Set<String> =
    if (finds.isEmpty()) {
        emptySet()
    } else {
        rows("SELECT * FROM \$records;", mapOf("records" to finds.map { RecordId(TABLE, it) }))
            .filter { change <= checkNotNull(it.long("at")) }
            .mapTo(linkedSetOf()) { checkNotNull(it.string("mention")) }
    }

/** Ask for the oldest change that waits, and for the oldest one of which waiting work asks what ended since. */
internal const val OLDEST_CHANGE =
    "SELECT VALUE sequence FROM stored_invalidation WITH INDEX stored_invalidation_order WHERE sequence > 0 ORDER BY sequence LIMIT 1"
internal const val OLDEST_CARRIED =
    "SELECT VALUE carried FROM stored_work WITH INDEX stored_work_carried WHERE carried > 0 ORDER BY carried LIMIT 1"

/**
 * Whether an event is still to read the values that a change up to the one numbered [at] had. Those are kept as they were,
 * so what ended since has to be known until then. A deadline waits with its moment alone, and what runs for it reads the row
 * as it is by then. A Kotlin handler never asks what ended.
 */
private fun Transaction.carriedSince(at: Long): Boolean =
    listOf(OLDEST_CHANGE, OLDEST_CARRIED).any { question -> rows("$question;").any { it.getLong() <= at } }

/** At most [limit] rows that something which ended is still stored in, or null when there is none left anywhere. */
internal fun Transaction.outdated(limit: Int): List<Value>? {
    for ((find, at) in ended()) {
        val left =
            rows(
                "SELECT * FROM stored_value WHERE mentions CONTAINS \$mention AND at <= \$at LIMIT \$limit;",
                mapOf("mention" to find, "at" to at, "limit" to limit),
            )
        if (left.isNotEmpty()) return left
        if (!carriedSince(at)) delete(TABLE, find)
    }
    return null
}

/** The rows of the [guarded] declarations that one of [finds] finds, and that no rule keeps up to date. */
internal fun Transaction.guards(
    finds: Set<String>,
    guarded: Set<String>,
): Set<StoredAddress> =
    if (guarded.isEmpty()) {
        emptySet()
    } else {
        mentioning(finds, "declaration IN \$guarded", mapOf("guarded" to guarded.toList()))
    }

/** At most [limit] rows of every other declaration that one of [finds] finds, and that no rule keeps up to date. */
internal fun Transaction.unguarded(
    finds: Set<String>,
    guarded: Set<String>,
    limit: Int,
): Set<StoredAddress> =
    mentioning(finds, "declaration NOT IN \$guarded LIMIT \$limit", mapOf("guarded" to guarded.toList(), "limit" to limit))

private fun Transaction.mentioning(
    finds: Set<String>,
    condition: String,
    parameters: Map<String, Any?>,
): Set<StoredAddress> {
    val found = rows("${ListLookup.ValueMentions.asking("VALUE address")} AND $condition;", parameters + ("mentions" to finds.toList()))
    return unmaintained(found.map { StoredAddress.decode(it.getString()) })
}

/** Every row that one of [finds] finds, and that no rule keeps up to date. */
internal fun Transaction.mentioning(finds: Set<String>): Set<StoredAddress> =
    if (finds.isEmpty()) emptySet() else mentioning(finds, "true", emptyMap())

/** The rows of [declarations] that belong to one of [owners], and that no rule keeps up to date. */
internal fun Transaction.owned(
    owners: Set<String>,
    declarations: Set<String>,
): Set<StoredAddress> {
    if (declarations.isEmpty()) return emptySet()
    val found =
        rows(
            "${ListLookup.ValueOwners.asking("VALUE address")} AND declaration IN \$declarations;",
            mapOf("owners" to owners.toList(), "declarations" to declarations.toList()),
        )
    return unmaintained(found.map { StoredAddress.decode(it.getString()) })
}

/** Those of [addresses] that no rule keeps up to date. */
internal fun Transaction.unmaintained(addresses: Collection<StoredAddress>): Set<StoredAddress> {
    if (addresses.isEmpty()) return emptySet()
    val records = addresses.map { RecordId("stored_production", it.encoded) }
    val maintained = rows("SELECT VALUE address FROM \$records;", mapOf("records" to records)).mapTo(hashSetOf()) { it.getString() }
    return addresses.filterTo(linkedSetOf()) { it.encoded !in maintained }
}

internal fun encodeMentions(mentions: List<Mention>): String =
    JsonArray(
        mentions.map { mention ->
            JsonArray(
                listOf(
                    JsonArray(mention.foundBy.map(::JsonPrimitive)),
                    JsonPrimitive(ValuePath.serializer.toJsonCode(mention.at)),
                    JsonPrimitive(mention.leavesNull),
                ),
            )
        },
    ).toString()

private fun decodeMentions(encoded: String): List<Mention> =
    Json.parseToJsonElement(encoded).jsonArray.map { mention ->
        val (foundBy, at, leavesNull) = mention.jsonArray
        Mention(
            foundBy.jsonArray.mapTo(linkedSetOf()) { it.jsonPrimitive.content },
            ValuePath.serializer.fromJsonCode(at.jsonPrimitive.content),
            leavesNull.jsonPrimitive.boolean,
        )
    }
