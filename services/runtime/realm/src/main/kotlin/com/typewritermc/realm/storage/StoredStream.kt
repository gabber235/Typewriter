package com.typewritermc.realm.storage

import skirout.editor.v1.stored.StoredBatch
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredRow
import skirout.editor.v1.type_catalog.DataValue
import java.util.UUID

/** A fresh stream per follow installation. Only batches sent to this follower consume its sequence. */
internal class StoredStream(
    private val engineEpoch: String,
    private var previous: StoredSnapshot,
) {
    private var stream = UUID.randomUUID().toString()
    private var sequence = 0L

    fun snapshot(): StoredBatch = batch(previous, previous.rows.keys)

    fun advance(current: StoredSnapshot): StoredBatch {
        require(current.prefix >= previous.prefix)
        if (previous.stream != current.stream || !current.lifetimes.keys.containsAll(previous.lifetimes.keys)) {
            // A forgotten owner invalidates the snapshot, including its previously observed lifetime.
            stream = UUID.randomUUID().toString()
            sequence = 0L
        }
        val changed = (previous.rows.keys + current.rows.keys).filter { previous.rows[it] != current.rows[it] }
        previous = current
        sequence = Math.incrementExact(sequence)
        return batch(current, changed)
    }

    private fun batch(
        current: StoredSnapshot,
        keys: Collection<StoredAddress>,
    ) = StoredBatch(
        stream = stream,
        sequence = sequence,
        engineEpoch = engineEpoch,
        decidedThrough = current.prefix,
        changes =
            keys.map { key ->
                StoredRow(place = key.wire(), value = current.rows[key]?.let { DataValue.serializer.fromJson(it) })
            },
        lifetimes =
            current.lifetimes.map { (owner, token) ->
                StoredLifetime(owner = DataValue.serializer.fromJsonCode(owner), token = token)
            },
    )
}
