package com.typewritermc.engine.stored

import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.type_catalog.DataValue

internal fun StoredCodec.capture(
    write: Write,
    view: StoredView,
    run: WriteRun,
    published: PublishedValues? = null,
) = capture(encode(write), view, guarded = false, run, published)

internal fun StoredCodec.capture(
    write: GuardedWrite,
    view: StoredView,
    run: WriteRun,
    published: PublishedValues? = null,
) = capture(encode(write), view, guarded = true, run, published)

internal fun StoredCodec.probe(
    call: DataValue,
    view: StoredView,
    run: WriteRun,
    published: PublishedValues? = null,
    read: (StoredPlace) -> Unit = {},
): EvaluatedWrite = evaluate(call, evaluation(view.values, run, published, read))

internal fun StoredCodec.capture(
    call: DataValue,
    view: StoredView,
    guarded: Boolean,
    run: WriteRun,
    published: PublishedValues? = null,
): EncodedStoredCall {
    val result = probe(call, view, run, published)
    val owners =
        identities(call) +
            result.expected.keys
                .flatMap { wire(it).keys }
                .flatMap { key ->
                    when (val owner = key.owner) {
                        is StoredOwner.OneWrapper -> listOf(owner.value)
                        is StoredOwner.GroupWrapper -> owner.value
                        is StoredOwner.Unknown -> error("Unknown owner")
                    }
                }.distinct()
    val submission =
        StoredSubmission(
            engine = "",
            epoch = "",
            sequence = 0,
            lifetimes = owners.map { owner -> StoredLifetime(owner = owner, token = view.lifetimes.getValue(owner)) },
            call = call,
            run = run.id,
        )
    return EncodedStoredCall(StoredSubmission.serializer.toBytes(submission).toByteArray(), guarded)
}

/** Rebuild the overlay in submission order. A previous lifetime can never predict a value after a wipe. */
internal fun StoredCodec.predicted(
    view: StoredView,
    pending: List<QueuedSubmission>,
    published: PublishedValues? = null,
    unresolved: MutableSet<StoredPlace> = view.pending.toMutableSet(),
    read: (StoredPlace) -> Unit = {},
): Map<StoredPlace, DataValue> {
    if (pending.isEmpty()) return view.values
    val rows = view.values.toMutableMap()
    for (entry in pending) {
        val submission = StoredSubmission.serializer.fromBytes(entry.payload.toByteString())
        if (!submission.belongsTo(view)) continue
        var waiting = false
        val ledger =
            evaluation(rows, WriteRun(submission.run, entry.admitted), published) { place ->
                read(place)
                if (unresolved.overlaps(place)) waiting = true
            }
        val result = prediction(submission.call, ledger) ?: continue
        if (waiting) {
            result.changes.keys.mapTo(unresolved) { wire(it) }
            continue
        }
        result.changes.forEach { (place, record) ->
            if (record == null) {
                rows.remove(wire(place))
            } else {
                rows[wire(place)] = encodeRow(published?.execution, place, record)
            }
        }
    }
    return rows
}

private fun Set<StoredPlace>.overlaps(place: StoredPlace) = any { covers(it, place) || covers(place, it) }

internal fun StoredCodec.evaluation(
    rows: Map<StoredPlace, DataValue>,
    run: WriteRun,
    published: PublishedValues? = null,
    read: (StoredPlace) -> Unit = {},
) = ledger(published?.execution, run) { query ->
    read(query)
    rows[query]
}

/** A removed or incompatible declaration leaves the authoritative decision to the realm. */
private fun StoredCodec.prediction(
    call: DataValue,
    ledger: com.typewritermc.stored.WriteEvaluation,
): EvaluatedWrite? {
    try {
        return evaluate(call, ledger)
    } catch (_: IllegalArgumentException) {
        return null
    } catch (failure: IllegalStateException) {
        if (failure is java.util.concurrent.CancellationException) throw failure
        return null
    }
}

private fun StoredSubmission.belongsTo(view: StoredView) = lifetimes.all { view.lifetimes[it.owner] == it.token }
