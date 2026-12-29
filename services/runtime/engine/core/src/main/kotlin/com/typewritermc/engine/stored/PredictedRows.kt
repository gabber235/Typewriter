package com.typewritermc.engine.stored

import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.formula.execution.RowReader
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.formula.execution.mentions
import com.typewritermc.protocol.transport.generated.TRANSPORT_LIMITS
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.LARGEST_REPORT_BYTES
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.goesWith
import com.typewritermc.stored.mentionsOnEnd
import com.typewritermc.stored.owners
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.KeptCall
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.stored.SubmittedCall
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
): EvaluatedWrite = evaluate(call, evaluation(view.values, run, published, read = read))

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
                .flatMap { wire(it).owners }
                .distinct()
    val lifetimes = owners.map { owner -> StoredLifetime(owner = owner, token = view.lifetimes.getValue(owner)) }

    fun payload(submitted: SubmittedCall): ByteArray {
        val submission =
            StoredSubmission(
                engine = "",
                epoch = "",
                sequence = 0,
                lifetimes = lifetimes,
                call = submitted,
                run = run.id,
                seen = view.seen,
            )
        return StoredSubmission.serializer.toBytes(submission).toByteArray()
    }
    val sent = payload(SubmittedCall.SentWrapper(call))
    if (sent.size <= MAX_CALL_BYTES) return EncodedStoredCall(sent, guarded)
    // The transport never sends a larger request, and one that waits for it would hold up every write after it. Only what
    // a server says of itself may be larger, since a write that anyone's play causes has no reason to be.
    result.refusal?.let { throw CaptureRefused(it.message) }
    val report = DataValue.serializer.toBytes(call).toByteArray()
    if (!result.changes.values.all { it is ServerReport } || report.size > LARGEST_REPORT_BYTES) throw CaptureRefused(CALL_TOO_LARGE)
    val kept = KeptCall(digest = ArtifactDigest.sha256(report).value, size = report.size.toLong())
    return EncodedStoredCall(payload(SubmittedCall.KeptWrapper(kept)), guarded, kept = report)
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
        // A report the realm keeps apart is not here to read. It shows once the realm stored it.
        val call = (submission.call as? SubmittedCall.SentWrapper)?.value ?: continue
        var waiting = false
        val ledger =
            evaluation(rows, WriteRun(submission.run, entry.admitted), published, { mentioning(rows, it, published) }) { place ->
                read(place)
                if (unresolved.overlaps(place)) waiting = true
            }
        val result = prediction(call, ledger) ?: continue
        if (waiting) {
            result.changes.keys.mapTo(unresolved) { wire(it) }
            continue
        }
        applyPrediction(rows, result, published)
    }
    return rows
}

/**
 * [predicted] while the engine has no publication yet, for the writes a run before this one left waiting. It ends at the
 * first write that needs a publication, because nobody can tell yet what the ones after that would find.
 */
internal fun StoredCodec.predictedUnpublished(
    view: StoredView,
    pending: List<QueuedSubmission>,
    unresolved: MutableSet<StoredPlace> = view.pending.toMutableSet(),
    read: (StoredPlace) -> Unit = {},
): Map<StoredPlace, DataValue> = predicted(view, pending.takeWhile { readableUnpublished(it) }, published = null, unresolved, read)

/** Whether [entry] names nothing published. A report the realm keeps apart never does. */
private fun StoredCodec.readableUnpublished(entry: QueuedSubmission): Boolean {
    val call = StoredSubmission.serializer.fromBytes(entry.payload.toByteString()).call
    if (call is SubmittedCall.KeptWrapper) return true
    if (call !is SubmittedCall.SentWrapper) return false
    try {
        return !namesPublished(call.value)
    } catch (_: IllegalArgumentException) {
        return false
    } catch (_: IllegalStateException) {
        // An earlier deployment wrote it with a type this one does not have.
        return false
    }
}

/** Whether [call] was given published content, so only a publication can tell what it does. */
internal fun StoredCodec.namesPublished(call: DataValue): Boolean =
    inputs(call).let { it.resources.isNotEmpty() || it.changes.isNotEmpty() }

private fun StoredCodec.applyPrediction(
    rows: MutableMap<StoredPlace, DataValue>,
    result: EvaluatedWrite,
    published: PublishedValues?,
) {
    for ((ended, own) in result.ended) {
        val thing = encode(ended)
        val row = wire(own)
        rows.keys.removeIf { it.goesWith(thing, row) }
    }
    result.changes.forEach { (place, record) ->
        if (record == null) {
            rows.remove(wire(place))
        } else {
            rows[wire(place)] = encodeRow(published?.execution, place, record)
        }
    }
}

/** The places among [rows] that a write which ends [thing] empties, as far as this server knows them. */
private fun StoredCodec.mentioning(
    rows: Map<StoredPlace, DataValue>,
    thing: DataValue,
    published: PublishedValues?,
): List<StoredPlace> {
    val finds = thing.mentionsOnEnd()
    return rows.keys.filter { at ->
        mentions(published?.execution, place(at), rows.getValue(at)).any { mention -> mention.foundBy.any(finds::contains) }
    }
}

private fun Set<StoredPlace>.overlaps(place: StoredPlace) = any { reaches(it, place) || reaches(place, it) }

/** Without [mentioning] only the realm knows what a write that ends something empties, and [EvaluatedWrite] leaves it out. */
internal fun StoredCodec.evaluation(
    rows: Map<StoredPlace, DataValue>,
    run: WriteRun,
    published: PublishedValues? = null,
    mentioning: (DataValue) -> Collection<StoredPlace> = { emptyList() },
    read: (StoredPlace) -> Unit = {},
) = ledger(published?.execution, run, KnownRows(rows, read), mentioning = mentioning)

/** The [known] rows of this server, which tells what is [asked] of them. */
private class KnownRows(
    private val known: Map<StoredPlace, DataValue>,
    private val asked: (StoredPlace) -> Unit,
) : RowReader {
    override fun row(place: StoredPlace): DataValue? {
        asked(place)
        return known[place]
    }

    override fun rows(query: StoredPlace): Map<StoredPlace, DataValue> {
        asked(query)
        return known.found(query)
    }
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

/** What one request carries, less the engine, epoch and sequence the transport adds when it sends the call. */
private val MAX_CALL_BYTES = TRANSPORT_LIMITS.requestMaxBytes - 1_024

internal const val CALL_TOO_LARGE = "The stored write is too large to send to the realm"
