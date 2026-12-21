package com.typewritermc.realm.storage

import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.stored.StoredCodec
import skirout.editor.v1.type_catalog.DataValue
import java.time.Instant

/** A typed transaction sees only this attempt's observations. Validation still happens in the repository. */
internal fun StoredView.execute(
    codec: StoredCodec,
    call: DataValue,
    now: Instant = Instant.now(),
    execution: com.typewritermc.formula.execution.ExecutionValues? = null,
    occurrence: Boolean = false,
) {
    val evaluation =
        codec.ledger(execution, now) { place ->
            get(place.address())?.let { DataValue.serializer.fromJson(it) }
        }
    val result =
        try {
            codec.evaluate(call, evaluation)
        } catch (failure: IllegalArgumentException) {
            require(false, failure.message ?: "Stored operation is unavailable")
            return
        } catch (failure: IllegalStateException) {
            if (failure is java.util.concurrent.CancellationException) throw failure
            require(false, failure.message ?: "Stored operation is unavailable")
            return
        }
    result.refusal?.let { require(false, it.message) }
    result.changes.forEach { (place, value) ->
        val payload = value?.let { DataValue.serializer.toJson(codec.encodeRow(execution, place, it)) }
        val address = codec.wire(place).address()
        if (occurrence) requireExistingOwners(address) else requireSubmittedOwners(address)
        set(address, payload)
    }
}
