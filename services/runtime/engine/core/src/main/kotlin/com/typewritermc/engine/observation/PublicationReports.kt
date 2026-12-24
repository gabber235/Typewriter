package com.typewritermc.engine.observation

import com.typewritermc.protocol.transport.generated.ObservationsBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueChange
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueWatch
import com.typewritermc.services.libs.communicator.kv.LeaseState
import kotlinx.coroutines.flow.takeWhile
import skirout.editor.v1.watch.ContentReport
import skirout.editor.v1.watch.ObservationRow

/**
 * What the running engines of [service] in [realm] report of their publication now, read once by someone who is no
 * engine. It is empty while none runs, and null while the bucket cannot be read. An engine that restarts reports as two
 * until the earlier run's row ended.
 */
suspend fun publicationReports(
    buckets: KeyValueBuckets,
    realm: String,
    service: String,
): List<ContentReport>? {
    val bucket = (buckets.open(ObservationsBucket.name(realm)) as? KeyValueOpen.Opened)?.bucket ?: return null
    val watch = bucket.watch(RowKey(RowKind.PRODUCER, "*", "*", service, "*").text) as? KeyValueWatch.Watching ?: return null
    val reports = LinkedHashMap<String, ContentReport>()
    var caught = false
    watch.changes
        .takeWhile { change -> (change != KeyValueChange.Caught).also { caught = !it } }
        .collect { change ->
            if (change !is KeyValueChange.Put) return@collect
            val entry = RowLeaseCodec.decode(change.entry.value)?.takeIf { it.state is LeaseState.Held }
            val row = entry?.value?.row as? ObservationRow.ProducerWrapper
            if (row == null) reports -= change.entry.key else reports[change.entry.key] = row.value.content
        }
    return reports.values.toList().takeIf { caught }
}
