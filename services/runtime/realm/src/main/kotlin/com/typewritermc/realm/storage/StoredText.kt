package com.typewritermc.realm.storage

import com.surrealdb.RecordId
import com.surrealdb.Transaction
import com.surrealdb.Value
import java.util.UUID

private const val TABLE = "stored_text"

/**
 * The most bytes of one text in a row, which has a few of them. The database reads up to a thousand rows in one answer,
 * whatever limit it was asked for, and takes no answer of TiKV over 4 MB.
 */
private const val IN_ROW = 512

/** The most letters in a part. A letter takes up to three bytes, also when [PARTS_AT_ONCE] come in one answer. */
private const val IN_PART = 32 * 1_024
private const val PARTS_AT_ONCE = 32

/**
 * Text that can be of any length, for a field of a row. Short text is in the row itself. Longer text stands beside it in
 * parts, so that a list of rows never carries it. The schema deletes those parts with the row, or once it says something else.
 */
internal class StoredText(
    val text: String,
)

/** What the field of a row holds for [text], after the parts beside it are written. */
internal fun Transaction.held(text: StoredText): Any =
    if (text.text.encodeToByteArray().size <= IN_ROW) {
        text.text
    } else {
        text.text.parts().map { part ->
            val id = UUID.randomUUID().toString()
            put(TABLE, id, mapOf("text" to part))
            RecordId(TABLE, id)
        }
    }

/** The stored text [field] of each of [rows]. */
internal fun Transaction.texts(
    rows: List<Value>,
    field: String,
): List<String> {
    val held = rows.map { it.getObject().get(field) }
    val beside = held.filter { it.isArray }.flatMap { value -> value.getArray().map { it.getRecordId() } }
    val parts =
        beside.chunked(PARTS_AT_ONCE).flatMap { rows("SELECT id, text FROM \$records;", mapOf("records" to it)) }.associate {
            it
                .getObject()
                .get("id")
                .getRecordId()
                .id.string to checkNotNull(it.string("text"))
        }
    return held.map { value ->
        if (value.isArray) {
            value.getArray().joinToString("") { parts.getValue(it.getRecordId().id.string) }
        } else {
            value.getString()
        }
    }
}

/** The stored text [field] of this [row]. */
internal fun Transaction.text(
    row: Value,
    field: String,
): String = texts(listOf(row), field).single()

private fun String.parts(): List<String> =
    buildList {
        var from = 0
        while (from < this@parts.length) {
            var to = minOf(from + IN_PART, this@parts.length)
            // Half a sign is no text, so a sign of two halves stays whole.
            if (to < this@parts.length && this@parts[to - 1].isHighSurrogate()) to--
            add(substring(from, to))
            from = to
        }
    }
