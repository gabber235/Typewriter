package com.typewritermc.realm.storage

import skirout.editor.v1.stored.StoredBatch
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredRow
import skirout.editor.v1.type_catalog.DataValue
import java.util.UUID
import skirout.editor.v1.stored.StoredOutcome as WireOutcome

/** A fresh stream per follow installation. Only batches sent to this follower consume its sequence. */
internal class StoredStream(
    private val engineEpoch: String,
    private var previous: StoredSnapshot,
) {
    private var stream = UUID.randomUUID().toString()
    private var sequence = 0L

    fun snapshot(): StoredBatch = batch(previous, previous.rows.keys + previous.pending)

    fun advance(
        current: StoredSnapshot,
        outcomes: List<WireOutcome> = emptyList(),
    ): StoredBatch {
        require(current.prefix >= previous.prefix)
        if (previous.stream != current.stream || !current.lifetimes.keys.containsAll(previous.lifetimes.keys)) {
            // A forgotten owner invalidates the snapshot, including its previously observed lifetime.
            stream = UUID.randomUUID().toString()
            sequence = 0L
        }
        val changed =
            (previous.rows.keys + current.rows.keys + previous.pending + current.pending).filter {
                previous.rows[it] != current.rows[it] || (it in previous.pending) != (it in current.pending)
            }
        previous = current
        sequence = Math.incrementExact(sequence)
        return batch(current, changed, outcomes)
    }

    private fun batch(
        current: StoredSnapshot,
        keys: Collection<StoredAddress>,
        outcomes: List<WireOutcome> = emptyList(),
    ) = StoredBatch(
        stream = stream,
        sequence = sequence,
        engineEpoch = engineEpoch,
        decidedThrough = current.prefix,
        changes =
            keys.map { key ->
                StoredRow(
                    place = key.wire(),
                    value = current.rows[key]?.let { DataValue.serializer.fromJson(it) },
                    pending = key in current.pending,
                )
            },
        lifetimes =
            current.lifetimes.map { (owner, token) ->
                StoredLifetime(owner = DataValue.serializer.fromJsonCode(owner), token = token)
            },
        outcomes = outcomes,
        seen = current.sequence,
    )
}
