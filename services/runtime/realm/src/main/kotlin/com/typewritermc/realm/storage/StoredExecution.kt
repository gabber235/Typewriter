package com.typewritermc.realm.storage

import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteEvaluation
import skirout.editor.v1.type_catalog.DataValue
import java.time.Instant

/** A typed transaction sees only this attempt's observations. Validation still happens in the repository. */
internal fun StoredView.execute(
    codec: StoredCodec,
    call: DataValue,
    now: Instant = Instant.now(),
) {
    val evaluation =
        WriteEvaluation(
            load = { place ->
                get(codec.wire(place).address())?.let { codec.record(DataValue.serializer.fromJson(it)) }
            },
            now = now,
        )
    val result = try {
        codec.evaluate(call, evaluation)
    } catch (failure: IllegalArgumentException) {
        require(false, "Stored operation is unavailable")
        return
    } catch (failure: IllegalStateException) {
        if (failure is java.util.concurrent.CancellationException) throw failure
        require(false, "Stored operation is unavailable")
        return
    }
    result.refusal?.let { require(false, it.message) }
    result.changes.forEach { (place, value) ->
        val payload = value?.let { DataValue.serializer.toJson(codec.encode(it as Stored)) }
        val address = codec.wire(place).address()
        requireSubmittedOwners(address)
        set(address, payload)
    }
}
