package com.typewritermc.realm.storage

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
        codec.ledger(execution, run, { thing -> mentioning(thing.ownerKey(), guarded).map { it.wire() } }) { place ->
            get(place.address())?.let { DataValue.serializer.fromJson(it) }
        }
    val result = answered { codec.evaluate(call, evaluation) } ?: return
    result.refusal?.let { require(false, it.message) }
    requireReporter(result, reporter)
    val subscribed = execution?.let { SubscribedChanges(this, codec, it, run, result.previous, result.changes) }
    result.changes.forEach { (place, value) ->
        store(codec, execution, place, value, anyone = occurrence || place in result.emptied)
    }
    if (result.ended.isNotEmpty()) end(codec, execution, result, guarded)
    subscribed?.bind()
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
    val rows = addresses.associate { address -> codec.place(address.wire()) to stored(address) }
    val values =
        rows.mapValues { (place, row) ->
            row?.let {
                readable(
                    "What is left at ${place.declaration}",
                ) { codec.decodeRow(execution, place, DataValue.serializer.fromJson(it)) }
            }
        }
    val subscribed = execution?.let { SubscribedChanges(this, codec, it, run, values, values) }
    for ((place, row) in rows) {
        val address = codec.wire(place).address()
        set(address, row)
        val moments = execution?.let { readable("The moments of ${place.declaration}") { it.moments(place, values[place]) } }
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

/** The changes of variables that entries follow, from [previous] to [next]. Create it before the changes are set, and [bind] it after. */
@Suppress("LongParameterList")
private class SubscribedChanges(
    private val view: StoredView,
    private val codec: StoredCodec,
    private val execution: ExecutionValues,
    private val run: WriteRun,
    previous: Map<Place, Any?>,
    private val next: Map<Place, Any?>,
) {
    private val entries =
        next.keys
            .mapNotNull { place ->
                val variable = (place.declaration as? Declaration.Content)?.resource?.toSkir()
                execution.subscribers[variable]?.let { followers -> place to followers.map { it.value } }
            }.toMap()

    private val before = entries.keys.associateWith { filled(it, previous[it]) }

    fun bind() =
        entries.forEach { (place, followers) ->
            view.subscribe(codec.wire(place).address(), StoredSubscription(followers, before[place], filled(place, next[place])))
        }

    /**
     * The [row] at [place] with the default of everything it does not keep, as the write has changed the rows so far, or
     * null when it keeps everything. The write stands without that default, and the events that need it are refused later.
     */
    private fun filled(
        place: Place,
        row: Any?,
    ): JsonElement? {
        val variable = (place.declaration as Declaration.Content).resource.toSkir()
        val rows =
            execution.withStoredRows(run.now.toKotlinInstant()) { read ->
                view.fieldRow(read.address())?.let(DataValue.serializer::fromJson)
            }
        val filled =
            readable("The default of ${place.declaration}, for the events that follow it,") {
                // An empty default is one too, unlike one that cannot be read.
                rows.filled(variable, row)?.let { if (it == row) null else codec.encodeRow(execution, place, it) }
                    ?: DataValue.NULL.takeIf { row == null }
            }
        return filled?.let(DataValue.serializer::toJson)
    }
}

/** What [read] gives, or null when it cannot be read, with the cause kept in the log because nothing is refused for it. */
private fun <T : Any> readable(
    what: String,
    read: () -> T?,
): T? =
    try {
        read()
    } catch (failure: IllegalArgumentException) {
        unreadable(what, failure)
    } catch (failure: IllegalStateException) {
        if (failure is CancellationException) throw failure
        unreadable(what, failure)
    }

private fun unreadable(
    what: String,
    failure: RuntimeException,
): Nothing? {
    log.log(Level.WARNING, "$what cannot be read", failure)
    return null
}

private val log: Logger = Logger.getLogger("com.typewritermc.realm.storage.StoredExecution")
