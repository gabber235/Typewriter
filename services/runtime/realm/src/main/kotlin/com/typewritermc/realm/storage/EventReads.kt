package com.typewritermc.realm.storage

import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.FollowedValues
import com.typewritermc.formula.execution.RowReader
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Place
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.WaitingStart
import com.typewritermc.stored.WaitingStarts
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.waitingStarts
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.CancellationException
import kotlin.time.Instant
import kotlin.time.toKotlinInstant

/** What the field at [path] of the event [entry] says for [inputs]. */
internal fun ExecutionValues.field(
    entry: ResourceIdentity<*>,
    path: ValuePath,
    inputs: Map<String, Any?>,
): Any? = read(ValueLocation(resource = entry.resource.toSkir(), path = path), inputs, entry.path)

/**
 * This publication as the event that runs with [view] reads it at [now], with fields that roll from [rolls], from [rows] and
 * from what was told about some of them [then].
 */
internal fun ExecutionValues.seenBy(
    view: StoredView,
    now: Instant,
    rolls: FormulaRun = FormulaRun.Once,
    rows: RowReader = view.fieldRows,
    then: Map<Place, ToldOverrides?> = emptyMap(),
): ExecutionValues = withStoredRows(now, rolls, then, rows)

/** What [rows] hold, except that the row at [address] still holds what it did [then]. */
internal class RowsWithOneAsItWas(
    private val rows: RowReader,
    private val address: StoredAddress,
    private val then: DataValue,
) : RowReader {
    override fun row(place: StoredPlace): DataValue? = if (place.address() == address) then else rows.row(place)

    override fun rows(query: StoredPlace): Map<StoredPlace, DataValue> =
        rows.rows(query).mapValues { (place, row) -> if (place.address() == address) then else row }
}

/** Makes the [changes] of an event of [published], once for this [run]. */
internal fun StoredView.make(
    changes: Changes,
    run: WriteRun,
    published: ExecutionValues,
) {
    val codec = StoredCodec(published.catalog, published.bindings)
    val keeping = if (changes == Changes.NONE) changes else changes.copy(keeps = published.keepsOf(ResourceId(value = changes.resource)))
    execute(codec, codec.encode(keeping), run, published, occurrence = true)
}

/**
 * The links of the event [entry] of [published] start once this [run] is done, with what its variable [given] it and what its
 * changes keep: for the protagonist among that, or on one server when there is none, as for an event about no variable.
 */
internal fun StoredView.followed(
    entry: ResourceIdentity<*>,
    given: FollowedValues?,
    run: WriteRun,
    published: ExecutionValues,
) {
    val giving = { given?.given.orEmpty() + kept.mapValues { PortableValue.serializer.toJsonCode(it.value) } }
    val protagonist = given?.protagonist
    if (protagonist != null) {
        val owner = StoredCodec(published.catalog, published.bindings).encode(protagonist).ownerKey()
        return follow(StoredEvent.ForPlayer(entry, owner, giving))
    }
    val codec = StoredCodec(published.catalog, published.bindings)
    follow(
        StoredEvent.ForServer(entry, codec.wire(waitingStarts().place).address()) { row, refusal ->
            val waiting = codec.starts(row)
            val start = WaitingStart(run.id, entry.resource, run.now.toKotlinInstant(), refusal, given = giving(), path = entry.path)
            DataValue.serializer.toJson(codec.encode(waiting.with(start, published::isStillThere)))
        },
    )
}

private fun StoredCodec.starts(row: JsonElement?): WaitingStarts =
    row?.let { record(DataValue.serializer.fromJson(it)) as WaitingStarts } ?: WaitingStarts.NONE

/** The links of events of nobody that wait until a server starts them. */
internal fun StoredRepository.waiting(codec: StoredCodec): List<WaitingStart> =
    codec.starts(expected(codec.wire(waitingStarts().place).address())).starts

/** Whether the event of [start] is in this publication, in the use it began in. */
private fun ExecutionValues.isStillThere(start: WaitingStart): Boolean {
    val event = start.event.toSkir()
    return event in records && copiesOf(event).any { it.path == start.path }
}

/** The player an event runs for, which is the key of its variable that is called so, or null when it has none. */
internal val FollowedValues.protagonist: Protagonist? get() = reads[PROTAGONIST_SLOT] as? Protagonist

/** What [read] gives, or null with this evaluation refused when it cannot be answered. */
internal fun <T : Any> StoredView.answered(read: () -> T?): T? = readOr(read, this::refuse)

private fun StoredView.refuse(failure: RuntimeException): Nothing? {
    require(false, failure.message ?: "Stored operation is unavailable")
    return null
}
