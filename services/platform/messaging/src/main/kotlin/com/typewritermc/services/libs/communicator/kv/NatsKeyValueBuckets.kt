package com.typewritermc.services.libs.communicator.kv

import com.typewritermc.services.libs.communicator.nats.NatsConnection
import io.natskt.api.NatsClientException
import io.natskt.jetstream.api.JetStreamApiException
import io.natskt.jetstream.api.consumer.JetStreamHeartbeatException
import io.natskt.jetstream.api.kv.KeyValueOperation
import io.natskt.jetstream.api.kv.KeyValueWatchEvent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.takeWhile
import java.io.IOException
import kotlin.time.Duration
import io.natskt.jetstream.api.kv.KeyValueBucket as NatsBucket

/**
 * The key value buckets of one NATS connection, through JetStream. A key whose time to live ran out reads as absent
 * although the broker keeps its expiry marker for a while; a create over such a marker succeeds. A request natskt gives
 * up on surfaces from natskt as a cancellation; it is a failure here unless the caller itself was cancelled, so the
 * caller retries it. natskt's own failures and transport I/O errors are failures; anything else is a bug and propagates.
 */
class NatsKeyValueBuckets(
    private val connection: NatsConnection,
) : KeyValueBuckets {
    override suspend fun open(name: String): KeyValueOpen =
        attempt {
            val jetStream = connection.jetStream() ?: return@attempt KeyValueOpen.Failed(IllegalStateException("NATS is not connected"))
            try {
                KeyValueOpen.Opened(JetStreamBucket(jetStream.keyValueManager.get(name), broken()))
            } catch (missing: JetStreamApiException) {
                if (missing.error?.errCode == STREAM_NOT_FOUND) KeyValueOpen.Missing else throw missing
            }
        }

    override suspend fun ensure(bucket: KeyValueBucketDeclaration): KeyValueOpen =
        when (val opened = open(bucket.name)) {
            KeyValueOpen.Missing -> {
                attempt {
                    val jetStream =
                        connection.jetStream() ?: return@attempt KeyValueOpen.Failed(IllegalStateException("NATS is not connected"))
                    val created =
                        jetStream.keyValueManager.create {
                            name = bucket.name
                            history = 1
                            limitMarkerTtl = bucket.markerTtl
                        }
                    KeyValueOpen.Opened(JetStreamBucket(created, broken()))
                }
            }

            else -> {
                opened
            }
        }

    /** Waits until the connection this bucket was opened on breaks, counted from now. */
    private fun broken(): suspend () -> Unit {
        val opened = connection.breaks.value
        return { connection.breaks.first { it != opened } }
    }

    private suspend inline fun attempt(block: () -> KeyValueOpen): KeyValueOpen =
        try {
            block()
        } catch (failure: CancellationException) {
            currentCoroutineContext().ensureActive()
            KeyValueOpen.Failed(failure)
        } catch (failure: NatsClientException) {
            KeyValueOpen.Failed(failure)
        } catch (failure: IOException) {
            KeyValueOpen.Failed(failure)
        }

    /** One bucket of a connection: [broken] returns once that connection broke, which ends every watch of the bucket. */
    internal class JetStreamBucket(
        private val bucket: NatsBucket,
        private val broken: suspend () -> Unit,
    ) : KeyValueBucket {
        override suspend fun get(key: String): KeyValueRead =
            try {
                val entry = bucket.get(key)
                when {
                    // natskt's key value get returns the broker's not found reply to a get of a missing key as an
                    // entry of revision 0, which no stored entry has. Remove once natskt's key value get fails with
                    // not found.
                    entry.revision == 0uL -> KeyValueRead.Absent

                    else -> entry.read()
                }
            } catch (failure: CancellationException) {
                currentCoroutineContext().ensureActive()
                KeyValueRead.Failed(failure)
            } catch (failure: JetStreamApiException) {
                if (failure.error?.code == NOT_FOUND) KeyValueRead.Absent else KeyValueRead.Failed(failure)
            } catch (failure: NatsClientException) {
                KeyValueRead.Failed(failure)
            } catch (failure: IOException) {
                KeyValueRead.Failed(failure)
            }

        /** A delete marker or the marker of an expired key reads as absent. */
        private fun io.natskt.jetstream.api.kv.KeyValueEntry.read(): KeyValueRead =
            when (operation) {
                KeyValueOperation.Delete, KeyValueOperation.Purge -> KeyValueRead.Absent
                else -> KeyValueRead.Found(KeyValueEntry(key, value, revision.toLong()))
            }

        override suspend fun create(
            key: String,
            value: ByteArray,
            ttl: Duration,
        ): KeyValueWrite = write { bucket.create(key, value, ttl) }

        override suspend fun update(
            key: String,
            value: ByteArray,
            ttl: Duration,
            revision: Long,
        ): KeyValueWrite = write { bucket.update(key, value, revision.toULong(), ttl) }

        override suspend fun keys(filter: String): KeyValueKeys =
            try {
                KeyValueKeys.Listed(bucket.keys(filter))
            } catch (failure: CancellationException) {
                currentCoroutineContext().ensureActive()
                KeyValueKeys.Failed(failure)
            } catch (failure: NatsClientException) {
                KeyValueKeys.Failed(failure)
            } catch (failure: IOException) {
                KeyValueKeys.Failed(failure)
            }

        /**
         * Watches through natskt's key value watch, which delivers the last entry of each matching key, then that it
         * caught up, then every later write. natskt reports the broker's expiry marker (`Nats-Marker-Reason: MaxAge`)
         * like a purge; a delete or purge only comes from outside this interface, so each removal reads as an expiry.
         * The changes end once the connection breaks, also when natskt subscribed the watch again after its own
         * reconnect, since what the broker sent meanwhile is lost; they also end when natskt fails the delivery, such
         * as when the broker's heartbeats stop or the connection closed, so the watcher watches again.
         */
        override suspend fun watch(filter: String): KeyValueWatch =
            try {
                KeyValueWatch.Watching(changes(bucket.watchEvents(filter)))
            } catch (failure: CancellationException) {
                currentCoroutineContext().ensureActive()
                KeyValueWatch.Failed(failure)
            } catch (failure: NatsClientException) {
                KeyValueWatch.Failed(failure)
            } catch (failure: IOException) {
                KeyValueWatch.Failed(failure)
            }

        private fun changes(events: Flow<KeyValueWatchEvent>): Flow<KeyValueChange> {
            val delivered =
                events
                    .map<KeyValueWatchEvent, KeyValueChange?> { it.change() }
                    .catch { failure -> if (!failure.endsWatch()) throw failure }
                    .onCompletion { cause -> if (cause == null) emit(null) }
            val ended =
                flow<KeyValueChange?> {
                    broken()
                    emit(null)
                }
            return merge(delivered, ended).takeWhile { it != null }.map { it!! }
        }

        private fun Throwable.endsWatch() = this is NatsClientException || this is IOException || this is JetStreamHeartbeatException

        private fun KeyValueWatchEvent.change(): KeyValueChange =
            when (this) {
                KeyValueWatchEvent.CaughtUp -> {
                    KeyValueChange.Caught
                }

                is KeyValueWatchEvent.Update -> {
                    when (entry.operation) {
                        KeyValueOperation.Delete, KeyValueOperation.Purge -> KeyValueChange.Expired(entry.key)
                        else -> KeyValueChange.Put(KeyValueEntry(entry.key, entry.value, entry.revision.toLong()))
                    }
                }
            }

        private suspend inline fun write(block: () -> ULong): KeyValueWrite =
            try {
                KeyValueWrite.Written(block().toLong())
            } catch (failure: CancellationException) {
                currentCoroutineContext().ensureActive()
                KeyValueWrite.Failed(failure)
            } catch (failure: JetStreamApiException) {
                if (failure.error?.errCode == WRONG_LAST_SEQUENCE) KeyValueWrite.Conflict else KeyValueWrite.Failed(failure)
            } catch (failure: NatsClientException) {
                KeyValueWrite.Failed(failure)
            } catch (failure: IOException) {
                KeyValueWrite.Failed(failure)
            }
    }

    private companion object {
        /** JetStream's error code for a write whose expected last revision is not the key's. */
        const val WRONG_LAST_SEQUENCE = 10071

        /** JetStream's error code for a stream, and so a bucket, that does not exist. */
        const val STREAM_NOT_FOUND = 10059

        const val NOT_FOUND = 404
    }
}
