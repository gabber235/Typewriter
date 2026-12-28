package com.typewritermc.realm.storage

import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.identity.Engine
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Due
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.type_catalog.DataValue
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
    val evaluation =
        codec.ledger(execution, run) { place ->
            get(place.address())?.let { DataValue.serializer.fromJson(it) }
        }
    val result = answered { codec.evaluate(call, evaluation) } ?: return
    result.refusal?.let { require(false, it.message) }
    requireReporter(result, reporter)
    val subscribed = execution?.let { SubscribedChanges(this, codec, it, run, result.changes) }
    result.changes.forEach { (place, value) ->
        val payload = value?.let { DataValue.serializer.toJson(codec.encodeRow(execution, place, it)) }
        val address = codec.wire(place).address()
        if (occurrence) requireExistingOwners(address) else requireSubmittedOwners(address)
        set(address, payload)
        armDue(codec, place, value)
        execution?.let { armEvents(it, address, place, value) }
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
    val variable = (place.declaration as? Declaration.Content)?.resource?.toSkir() ?: return
    val events = execution.waitingFor(variable).ifEmpty { return }
    answered { events.associate { it.encoded to it.moment(execution, value) } }?.let { arm(address, it) }
}

/** The [changes] of variables that entries follow. Create it before the changes are set, and [bind] it after. */
private class SubscribedChanges(
    private val view: StoredView,
    private val codec: StoredCodec,
    private val execution: ExecutionValues,
    private val run: WriteRun,
    changes: Map<Place, Any?>,
) {
    private val entries =
        changes.keys
            .mapNotNull { place ->
                val variable = (place.declaration as? Declaration.Content)?.resource?.toSkir()
                execution.subscribers[variable]?.let { followers -> place to followers.map { it.value } }
            }.toMap()

    private val before = entries.keys.associateWith(::filled)

    fun bind() =
        entries.forEach { (place, followers) ->
            view.subscribe(codec.wire(place).address(), StoredSubscription(followers, before[place], filled(place)))
        }

    /**
     * The row at [place] with the default of everything it does not keep, as the write has changed the rows so far, or null
     * when it keeps everything.
     */
    private fun filled(place: Place): JsonElement? {
        val declaration = place.declaration as Declaration.Content
        val rows =
            execution.withStoredRows(run.now.toKotlinInstant()) { read ->
                view.fieldRow(read.address())?.let(DataValue.serializer::fromJson)
            }
        val row = view.fieldRow(codec.wire(place).address())?.let { execution.decode(declaration, DataValue.serializer.fromJson(it)) }
        val filled =
            try {
                rows.filled(declaration.resource.toSkir(), row)
            } catch (failure: IllegalArgumentException) {
                unreadable(place, failure)
            } catch (failure: IllegalStateException) {
                if (failure is CancellationException) throw failure
                unreadable(place, failure)
            }
        return filled?.takeIf { it != row }?.let { DataValue.serializer.toJson(codec.encodeRow(execution, place, it)) }
    }

    /** The write stands without the default. The events that need it are refused later, so the cause is kept here. */
    private fun unreadable(
        place: Place,
        failure: RuntimeException,
    ): Nothing? {
        log.log(Level.WARNING, "The default of ${place.declaration} cannot be read for the events that follow it", failure)
        return null
    }

    private companion object {
        val log: Logger = Logger.getLogger(SubscribedChanges::class.java.name)
    }
}
