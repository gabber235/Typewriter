package com.typewritermc.services.libs.communicator.kv

import com.typewritermc.services.libs.communicator.nats.NatsConnection
import io.natskt.api.JetStreamMessage
import io.natskt.api.Message
import io.natskt.api.NatsClientException
import io.natskt.jetstream.api.AckPolicy
import io.natskt.jetstream.api.DeliverPolicy
import io.natskt.jetstream.api.JetStreamApiException
import io.natskt.jetstream.api.JetStreamClient
import io.natskt.jetstream.api.ReplayPolicy
import io.natskt.jetstream.api.consumer.PushConsumer
import io.natskt.jetstream.api.kv.KeyValueOperation
import io.natskt.jetstream.client.KV_OPERATION_HEADER
import io.natskt.jetstream.client.MARKER_REASON_HEADER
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
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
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
                KeyValueOpen.Opened(JetStreamBucket(jetStream.keyValueManager.get(name), jetStream, ::inbox, broken()))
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
                    KeyValueOpen.Opened(JetStreamBucket(created, jetStream, ::inbox, broken()))
                }
            }

            else -> {
                opened
            }
        }

    /** A new inbox subject under this connection's inbox prefix, which its grants let it receive on. */
    private fun inbox(): String {
        val prefix = connection.connectedInboxPrefix() ?: throw IOException("NATS is not connected")
        return prefix + UUID.randomUUID().toString().replace("-", "")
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

    /**
     * One bucket of a connection: [inbox] names a new subject the connection may receive on, and [broken] returns once
     * that connection broke, which ends every watch of the bucket.
     */
    internal class JetStreamBucket(
        private val bucket: NatsBucket,
        private val jetStream: JetStreamClient,
        private val inbox: () -> String,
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
         * Watches through a consumer of the bucket's stream that delivers the last message of each matching key, then
         * every later one. natskt's own key value watch drops its end of the replay, so the consumer's pending count at
         * creation tells when the replay is done. natskt reports the broker's expiry marker
         * (`Nats-Marker-Reason: MaxAge`) like a purge; a delete or purge only comes from outside this interface, so each
         * removal reads as an expiry. The changes end once the connection breaks or natskt fails the delivery; an idle
         * consumer is removed by the broker after [INACTIVE].
         */
        override suspend fun watch(filter: String): KeyValueWatch =
            try {
                val consumer =
                    jetStream.stream("KV_${bucket.name}").createPushConsumer {
                        deliverSubject = inbox()
                        deliverPolicy = DeliverPolicy.LastPerSubject
                        filterSubject = "\$KV.${bucket.name}.$filter"
                        ackPolicy = AckPolicy.None
                        maxDeliver = 1
                        replayPolicy = ReplayPolicy.Instant
                        flowControl = true
                        idleHeartbeat = HEARTBEAT
                        inactiveThreshold = INACTIVE
                        memoryStorage = true
                        numReplicas = 1
                    }
                KeyValueWatch.Watching(changes(consumer, consumer.info.value?.numPending ?: 0L))
            } catch (failure: CancellationException) {
                currentCoroutineContext().ensureActive()
                KeyValueWatch.Failed(failure)
            } catch (failure: NatsClientException) {
                KeyValueWatch.Failed(failure)
            } catch (failure: IOException) {
                KeyValueWatch.Failed(failure)
            }

        private fun changes(
            consumer: PushConsumer,
            replayed: Long,
        ): Flow<KeyValueChange> {
            val delivered =
                flow {
                    var received = 0L
                    if (replayed == 0L) emit(KeyValueChange.Caught)
                    consumer.messages.collect { message ->
                        emit(message.change())
                        if (received < replayed) {
                            received++
                            if (received == replayed || message.metadata?.pending == 0uL) {
                                received = replayed
                                emit(KeyValueChange.Caught)
                            }
                        }
                    }
                }.catch { failure -> if (failure !is NatsClientException && failure !is IOException) throw failure }
            val ended =
                flow<KeyValueChange?> {
                    broken()
                    emit(null)
                }
            return merge(delivered, ended).takeWhile { it != null }.map { it!! }.onCompletion { consumer.close() }
        }

        private fun Message.change(): KeyValueChange {
            val key = subject.raw.removePrefix("\$KV.${bucket.name}.")
            val operation = headers?.get(KV_OPERATION_HEADER)?.firstOrNull()
            val marker = headers?.get(MARKER_REASON_HEADER)?.firstOrNull()
            return when {
                operation == "DEL" || operation == "PURGE" || marker != null -> KeyValueChange.Expired(key)
                else -> KeyValueChange.Put(KeyValueEntry(key, data ?: ByteArray(0), metadata().streamSequence.toLong()))
            }
        }

        private fun Message.metadata(): JetStreamMessage.Metadata =
            checkNotNull((this as? JetStreamMessage)?.metadata) { "A watch delivered a message without its stream sequence" }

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
        /** How often the broker tells an idle watch it is still there. */
        val HEARTBEAT = 5.seconds

        /** How long the broker keeps a watch's consumer once nobody receives it. */
        val INACTIVE = 30.seconds

        /** JetStream's error code for a write whose expected last revision is not the key's. */
        const val WRONG_LAST_SEQUENCE = 10071

        /** JetStream's error code for a stream, and so a bucket, that does not exist. */
        const val STREAM_NOT_FOUND = 10059

        const val NOT_FOUND = 404
    }
}
