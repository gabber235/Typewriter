package com.typewritermc.realm.storage

import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Changes
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WaitingStart
import com.typewritermc.stored.WaitingStarts
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.waitingStarts
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.CancellationException
import kotlin.time.Instant
import kotlin.time.toKotlinInstant

/** What the field at [path] of the event [entry] says for [inputs]. */
internal fun ExecutionValues.field(
    entry: ResourceId,
    path: ValuePath,
    inputs: Map<String, Any?>,
): Any? = read(ValueLocation(resource = entry, path = path), inputs)

/** This publication as the event that runs with [view] reads it at [now], with fields that roll from [rolls]. */
internal fun ExecutionValues.seenBy(
    view: StoredView,
    now: Instant,
    rolls: FormulaRun = FormulaRun.Once,
): ExecutionValues = withStoredRows(now, rolls) { place -> view.fieldRow(place.address())?.let(DataValue.serializer::fromJson) }

/** Makes the [changes] of an event of [published], once for this [run]. */
internal fun StoredView.make(
    changes: Changes,
    run: WriteRun,
    published: ExecutionValues,
) {
    val codec = StoredCodec(published.catalog, published.bindings)
    execute(codec, codec.encode(changes), run, published, occurrence = true)
}

/**
 * The links of the event [entry] of [published] start once this [run] is done: for [owner], whom the changed value is kept
 * for, or on one server when it is kept for nobody.
 */
internal fun StoredView.followed(
    entry: ResourceId,
    owner: String?,
    run: WriteRun,
    published: ExecutionValues,
) {
    if (owner != null) return follow(StoredEvent.ForPlayer(entry.value, owner))
    val codec = StoredCodec(published.catalog, published.bindings)
    follow(
        StoredEvent.ForServer(entry.value, codec.wire(waitingStarts().place).address()) { row, refusal ->
            val waiting = row?.let { codec.record(DataValue.serializer.fromJson(it)) as WaitingStarts } ?: WaitingStarts.NONE
            val start = WaitingStart(run.id, entry.toResourceId(), run.now.toKotlinInstant(), refusal)
            DataValue.serializer.toJson(codec.encode(waiting.with(start) { it.toSkir() in published.records }))
        },
    )
}

/** The player the row at this address is kept for, or null when it is not kept for one. */
internal fun StoredAddress.protagonist(codec: StoredCodec): Protagonist? =
    wire().keys.firstNotNullOfOrNull { key ->
        (key.value as? StoredKeyValue.OneWrapper)?.value?.let(codec::identity) as? Protagonist
    }

/** What [read] gives, or null with this evaluation refused when it cannot be answered. */
internal fun <T : Any> StoredView.answered(read: () -> T?): T? =
    try {
        read()
    } catch (failure: IllegalArgumentException) {
        refuse(failure)
    } catch (failure: IllegalStateException) {
        if (failure is CancellationException) throw failure
        refuse(failure)
    }

private fun StoredView.refuse(failure: RuntimeException): Nothing? {
    require(false, failure.message ?: "Stored operation is unavailable")
    return null
}
