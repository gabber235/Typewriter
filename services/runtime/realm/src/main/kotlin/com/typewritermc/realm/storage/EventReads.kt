package com.typewritermc.realm.storage

import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.StoredCodec
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.CancellationException

/** What the field at [path] of the event [entry] says for [inputs]. */
internal fun ExecutionValues.field(
    entry: ResourceId,
    path: ValuePath,
    inputs: Map<String, Any?>,
): Any? = read(ValueLocation(resource = entry, path = path), inputs)

/** The player the row at this address is kept for, or null when it is not kept for one. */
internal fun StoredAddress.protagonist(codec: StoredCodec): Protagonist? =
    wire().keys.firstNotNullOfOrNull { key ->
        (key.owner as? StoredOwner.OneWrapper)?.value?.let(codec::identity) as? Protagonist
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
