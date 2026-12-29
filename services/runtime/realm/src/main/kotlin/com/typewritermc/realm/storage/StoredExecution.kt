package com.typewritermc.realm.storage

import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.decodeRow
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.formula.execution.mentions
import com.typewritermc.identity.Engine
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Due
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import java.time.Instant
import java.util.concurrent.CancellationException
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.toJavaInstant
import kotlin.time.toKotlinInstant

/**
 * A typed transaction sees only this attempt's observations. Validation still happens in the repository. Only [reporter],
 * the engine proven to have sent [call], may change what is reported for it.
 */
internal fun StoredView.execute(
    codec: StoredCodec,
    call: DataValue,
    run: WriteRun,
    execution: ExecutionValues? = null,
    occurrence: Boolean = false,
    reporter: Engine? = null,
) {
    val guarded = execution?.run { guarded.mapTo(linkedSetOf(), ::declarationOf) }.orEmpty()
    val evaluation =
        codec.ledger(execution, run, directRows) { thing ->
            // What nothing can read any more is left to the cleanup, so that it never refuses the end of what it points to.
            mentioning(thing.ownerKey(), guarded).map { it.wire() }.filter { canRead(codec, execution, it) }
        }
    val result = answered { codec.evaluate(call, evaluation) } ?: return
    result.refusal?.let { require(false, it.message) }
    requireReporter(result, reporter)
    kept = result.kept
    emptied = result.emptied.mapTo(hashSetOf()) { codec.wire(it).address() }
    val subscribed =
        execution?.let {
            SubscribedChanges(
                this,
                codec,
                it,
                run,
                RowChanges(result.expected, result.previous, result.changes),
            )
        }
    result.changes.forEach { (place, value) ->
        store(codec, execution, place, value, anyone = occurrence || place in result.emptied)
    }
    if (result.ended.isNotEmpty()) end(codec, execution, result, guarded)
    subscribed?.bind()
}

/** Whether there is a [row] and it can be read. One that was found is gone by now when its owner was deleted since. */
private fun StoredView.canRead(
    codec: StoredCodec,
    execution: ExecutionValues?,
    row: StoredPlace,
): Boolean =
    readable("What is stored at ${row.declaration}") {
        directRows.row(row)?.let {
            codec.judgedRow(execution, codec.place(row), it)
            true
        }
    } == true

/** The [row] at [place] for a requirement, which cannot judge one from before a key of its variable changed. */
internal fun StoredCodec.judgedRow(
    execution: ExecutionValues?,
    place: Place,
    row: DataValue,
): Any? {
    check(execution?.hasPresentKeys(place) != false) { "This was made before its variable had its present keys" }
    return decodeRow(execution, place, row)
}

/** Stores [value] at [place], which belongs to someone the call names unless it may be [anyone]. */
private fun StoredView.store(
    codec: StoredCodec,
    execution: ExecutionValues?,
    place: Place,
    value: Any?,
    anyone: Boolean,
) {
    val row = value?.let { codec.encodeRow(execution, place, it) }
    val address = codec.wire(place).address()
    // Whoever ends something never has to know everyone who points to it.
    if (anyone) requireExistingOwners(address) else requireSubmittedOwners(address)
    set(address, row?.let(DataValue.serializer::toJson), row?.let { codec.mentions(execution, place, it) }.orEmpty())
    armDue(codec, place, value)
    execution?.let { armEvents(it, address, place, value) }
}

/** Keeps the [result] of the rule [key], which belongs at [place]. */
internal fun StoredView.produce(
    key: String,
    address: StoredAddress,
    result: Stored,
    codec: StoredCodec,
    place: Place,
) {
    val row = codec.encode(result)
    produce(key, address, DataValue.serializer.toJson(row), codec.mentions(null, place, row))
}

private fun StoredView.end(
    codec: StoredCodec,
    execution: ExecutionValues?,
    result: EvaluatedWrite,
    guarded: Set<String>,
) {
    for ((thing, row) in result.ended) end(codec.encode(thing).ownerKey(), codec.wire(row).address(), guarded)
    for ((place, value) in result.previous) {
        previous(codec.wire(place).address(), value?.let { DataValue.serializer.toJson(codec.encodeRow(execution, place, it)) })
    }
}

/**
 * Stores each of [addresses] as it reads now that something it pointed to ended, for the events that follow it and the
 * moments it says too. Nothing can refuse this, since the change that ended it is done.
 */
internal fun StoredView.empty(
    codec: StoredCodec,
    addresses: Set<StoredAddress>,
    run: WriteRun,
    execution: ExecutionValues?,
) {
    leave(codec, addresses.associateWith(::stored), run, execution)
}

/**
 * Stores each of [rows] with what it says is left there, for the events that follow it and the moments it says too, to whom
 * what went was gone before.
 */
internal fun StoredView.leave(
    codec: StoredCodec,
    rows: Map<StoredAddress, JsonElement?>,
    run: WriteRun,
    execution: ExecutionValues?,
) {
    val places =
        rows.keys.mapNotNull { address -> readable("A key of ${address.declaration}") { address to codec.place(address.wire()) } }.toMap()

    fun read(rows: Map<StoredAddress, JsonElement?>): Map<Place, Any?> =
        places.entries.associate { (address, place) ->
            val read = "What is left at ${place.declaration}"
            place to rows[address]?.let { readable(read) { codec.decodeRow(execution, place, DataValue.serializer.fromJson(it)) } }
        }
    val left = read(rows)
    val found = read(rows.mapValues { (address, _) -> stored(address) })
    val subscribed = execution?.let { SubscribedChanges(this, codec, it, run, RowChanges(found, left, left)) }
    for ((address, row) in rows) {
        val place = places[address]
        val mentions =
            row?.takeIf { place != null }?.let {
                val read = "What ${address.declaration} points to"
                readable(read) { codec.mentions(execution, checkNotNull(place), DataValue.serializer.fromJson(it)) }
            }
        set(address, row, mentions.orEmpty())
        previous(address, row)
        if (place == null) continue
        val moments = execution?.let { readable("The moments of ${place.declaration}") { it.moments(place, left[place]) } }
        moments?.let { arm(address, it) }
    }
    subscribed?.bind()
}

private fun StoredView.requireReporter(
    result: EvaluatedWrite,
    reporter: Engine?,
) {
    for ((place, value) in result.changes) {
        val report = value as? ServerReport ?: result.expected[place] as? ServerReport ?: continue
        require(report.engine == reporter, FOREIGN_REPORT)
    }
}

internal const val FOREIGN_REPORT = "Only the server itself can report what it has"

/** The realm ends a [value] with a time when that time passes. Without a value, nothing at [place] waits any longer. */
private fun StoredView.armDue(
    codec: StoredCodec,
    place: Place,
    value: Any?,
) {
    if (!codec.isDue(place.declaration)) return
    val address = codec.wire(place).address()
    arm(address, mapOf(address.dueSubscription to (value as Due?)?.at?.toJavaInstant()))
}

/** Every event that waits for a moment this variable says waits for what [value] says. One it cannot read refuses the write. */
private fun StoredView.armEvents(
    execution: ExecutionValues,
    address: StoredAddress,
    place: Place,
    value: Any?,
) {
    answered { execution.moments(place, value) }?.let { arm(address, it) }
}

/** What every event that waits for a moment the variable at [place] says waits for now it holds [value], or null without one. */
private fun ExecutionValues.moments(
    place: Place,
    value: Any?,
): Map<String, Instant?>? {
    val variable = (place.declaration as? Declaration.Content)?.resource?.toSkir() ?: return null
    return waitingFor(variable).ifEmpty { null }?.associate { it.encoded to it.moment(this, value) }
}

/**
 * The changes of variables that entries follow, from [found] to [next]. Whoever follows one is told it had [previous] before,
 * which is without everything that ended. Create it before the changes are set, and [bind] it after.
 */
private class SubscribedChanges(
    private val view: StoredView,
    private val codec: StoredCodec,
    private val execution: ExecutionValues,
    private val run: WriteRun,
    changes: RowChanges,
) {
    private val next = changes.next
    private val followed =
        next.keys
            .mapNotNull { place ->
                val variable = (place.declaration as? Declaration.Content)?.resource?.toSkir() ?: return@mapNotNull null
                if (variable !in execution.subscribers) return@mapNotNull null
                place to execution.followers(variable).map { (entry, fields) -> StoredFollower(entry.value, fields) }
            }.toMap()

    private val before = followed.keys.associateWith { filled(it, changes.previous[it]) }
    private val found =
        followed.keys.associateWith {
            if (changes.found[it] ==
                changes.previous[it]
            ) {
                before[it]
            } else {
                filled(it, changes.found[it])
            }
        }

    fun bind() =
        followed.forEach { (place, followers) ->
            val after = filled(place, next[place])
            val changed = execution.changedFields(found[place]?.row, after?.row)
            view.subscribe(codec.wire(place).address(), StoredFollowing(followers, changed, before[place]?.added, after?.added))
        }

    /** A [row] with every default, which is [added] apart when the stored one does not keep all of those itself. */
    private class Filled(
        val row: Any?,
        val added: JsonElement?,
    )

    /**
     * The [row] at [place] with the default of everything it does not keep, as the write has changed the rows so far, or
     * null when one cannot be read. The write stands without that default, and the events that need it are refused later.
     */
    private fun filled(
        place: Place,
        row: Any?,
    ): Filled? {
        val variable = (place.declaration as Declaration.Content).resource.toSkir()
        val rows = execution.withStoredRows(run.now.toKotlinInstant(), stored = view.fieldRows)
        return readable("The default of ${place.declaration}, for the events that follow it,") {
            val filled = rows.filled(variable, row)
            val added =
                when (filled) {
                    // An empty default is one too, unlike one that cannot be read.
                    null -> DataValue.NULL

                    row -> null

                    else -> codec.encodeRow(execution, place, filled)
                }
            Filled(filled, added?.let(DataValue.serializer::toJson))
        }
    }
}

/** What rows held as they were [found], which is their [previous] value once what ended is taken out of it, and hold [next]. */
private class RowChanges(
    val found: Map<Place, Any?>,
    val previous: Map<Place, Any?>,
    val next: Map<Place, Any?>,
)

/** What [read] gives, or null when it cannot be read, with the cause kept in the log because nothing is refused for it. */
internal fun <T : Any> readable(
    what: String,
    read: () -> T?,
): T? = readOr(read) { failure -> unreadable(what, failure) }

/**
 * What [read] gives, or [otherwise] when what is stored or published has no answer: a value that does not fit, or a formula
 * that failed. An answer that is only not there yet stops whoever asks, as a cancellation does.
 */
internal inline fun <T> readOr(
    read: () -> T,
    otherwise: (RuntimeException) -> T,
): T =
    try {
        read()
    } catch (failure: IllegalArgumentException) {
        otherwise(failure)
    } catch (failure: FailedEvaluation) {
        otherwise(failure)
    } catch (failure: IllegalStateException) {
        if (failure is CancellationException) throw failure
        otherwise(failure)
    }

private fun unreadable(
    what: String,
    failure: RuntimeException,
): Nothing? {
    log.log(Level.WARNING, "$what cannot be read", failure)
    return null
}

private val log: Logger = Logger.getLogger("com.typewritermc.realm.storage.StoredExecution")
