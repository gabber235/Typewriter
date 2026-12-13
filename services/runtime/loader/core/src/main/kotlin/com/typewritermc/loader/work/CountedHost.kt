package com.typewritermc.loader.work

import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.artifact.PublishResult
import com.typewritermc.loader.api.artifact.PublishSharedArtifact
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.artifact.SharedArtifactCatalog
import com.typewritermc.loader.api.artifact.SharedArtifactId
import com.typewritermc.loader.api.artifact.SharedArtifactProvenance
import com.typewritermc.loader.api.artifact.SharedArtifactRevision
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.artifact.ReconnectingSharedArtifactAccess
import com.typewritermc.services.libs.communicator.address.AddressPattern
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.transfer.TransportLimits
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.ReplyChannel
import com.typewritermc.services.libs.communicator.transport.SubscriptionOptions
import com.typewritermc.services.libs.communicator.transport.TransportResult
import com.typewritermc.services.libs.communicator.transport.TransportSubscription
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobMetadata
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.filetransfer.blob.StoreResult
import com.typewritermc.services.libs.http.core.HttpRequest
import com.typewritermc.services.libs.http.core.HttpResult
import com.typewritermc.services.libs.http.core.HttpTransport
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlin.time.Duration
import kotlin.time.TimeMark

/**
 * One ready messaging connection of the loader's service, generation [id] of [organizationId]'s binding. Its
 * communicator and buckets are reachable only as a [session] counted in the work it is taken for, or as a Realm's
 * [sharedArtifacts] counted once per whole operation, so no outbound operation of the loader or a runtime it hosts
 * escapes the count.
 */
class HostedConnection(
    val id: Long,
    val organizationId: String,
    private val communicator: Communicator,
    private val buckets: KeyValueBuckets,
) {
    /**
     * This connection as a session whose every outbound operation of its communicator and its buckets counts in
     * [work], from its start until its result is back in the calling coroutine. Inbound deliveries do not count here;
     * their handling counts at the dispatcher that runs it.
     */
    fun session(work: WorkSource): HostedMessagingSession =
        HostedMessagingSession(
            id = id,
            organizationId = organizationId,
            communicator = communicator.over { it.counted(work) },
            buckets = CountedBuckets(buckets, work),
        )

    companion object {
        /**
         * [realmId]'s shared artifacts over whichever of [connections] is current: each whole operation, its retries on
         * a busy receiver or a replaced connection and the pauses between them included, is one item of [work].
         */
        fun sharedArtifacts(
            connections: StateFlow<HostedConnection?>,
            realmId: String,
            work: WorkSource,
        ): SharedArtifactAccess = ReconnectingSharedArtifactAccess(realmId, connections.map { it?.uncounted() }).counted(work)
    }

    // The connection's own parts as a session, for an operation that counts as one item around all of its tries.
    private fun uncounted() =
        HostedMessagingSession(id = id, organizationId = organizationId, communicator = communicator, buckets = buckets)
}

/** This access with every operation counted in [work], from its start until its result is back in the calling coroutine. */
internal fun SharedArtifactAccess.counted(work: WorkSource): SharedArtifactAccess = CountedSharedArtifacts(this, work)

/**
 * This transport with every outbound operation counted in [work], from its start until its result is back in the
 * calling coroutine: a request until its reply arrives, a subscription until it is set up.
 */
internal fun MessageTransport.counted(work: WorkSource): MessageTransport = CountedTransport(this, work)

/** This HTTP transport with every exchange counted in [work] from its start until its response arrived. Closing it closes this transport. */
internal fun HttpTransport.counted(work: WorkSource): CountedHttpTransport = CountedHttpTransport(this, work)

/** An HTTP transport whose every exchange counts in [work]; see [counted]. */
internal class CountedHttpTransport(
    private val transport: HttpTransport,
    private val work: WorkSource,
) : HttpTransport,
    AutoCloseable {
    override suspend fun execute(request: HttpRequest): HttpResult =
        work.awaiting("http ${request.method} ${request.operation.value}") { transport.execute(request) }

    override fun close() {
        (transport as? AutoCloseable)?.close()
    }
}

/** Counts [operation] as item [name] for the subjects of the calling coroutine, until it returns or throws. */
private suspend inline fun <T> WorkSource.awaiting(
    name: String,
    operation: () -> T,
): T {
    val item = begin(name, currentCoroutineContext()[WorkSubjects]?.subjects)
    try {
        return operation()
    } finally {
        item.end()
    }
}

private class CountedTransport(
    private val transport: MessageTransport,
    private val work: WorkSource,
) : MessageTransport {
    override val system get() = transport.system

    override suspend fun openReplyChannel(): TransportResult<ReplyChannel> {
        val item = work.begin("reply channel", currentCoroutineContext()[WorkSubjects]?.subjects)
        var open = false
        try {
            val opened = transport.openReplyChannel()
            if (opened !is TransportResult.Success) return opened
            open = true
            return TransportResult.Success(
                object : ReplyChannel by opened.value {
                    override suspend fun close() {
                        try {
                            opened.value.close()
                        } finally {
                            item.end()
                        }
                    }
                },
            )
        } finally {
            // A channel that did not open ends its item; an open one ends it as it closes.
            if (!open) item.end()
        }
    }

    override suspend fun publish(message: OutboundMessage) = work.awaiting("publish ${message.address}") { transport.publish(message) }

    override suspend fun reply(
        message: OutboundMessage,
        limits: TransportLimits?,
        received: TimeMark?,
    ) = work.awaiting("reply ${message.address}") { transport.reply(message, limits, received) }

    override suspend fun request(
        message: OutboundMessage,
        timeout: Duration,
        limits: TransportLimits?,
    ): TransportResult<InboundMessage> = work.awaiting("request ${message.address}") { transport.request(message, timeout, limits) }

    override suspend fun subscribe(
        pattern: AddressPattern,
        options: SubscriptionOptions,
    ): TransportResult<TransportSubscription> = work.awaiting("subscribe $pattern") { transport.subscribe(pattern, options) }
}

private class CountedBuckets(
    private val buckets: KeyValueBuckets,
    private val work: WorkSource,
) : KeyValueBuckets {
    override suspend fun open(name: String) = work.awaiting("kv open $name") { buckets.open(name) }.counted(name)

    override suspend fun ensure(bucket: KeyValueBucketDeclaration) =
        work.awaiting("kv ensure ${bucket.name}") { buckets.ensure(bucket) }.counted(bucket.name)

    private fun KeyValueOpen.counted(name: String) =
        if (this is KeyValueOpen.Opened) KeyValueOpen.Opened(CountedBucket(name, bucket, work)) else this
}

private class CountedBucket(
    private val name: String,
    private val bucket: KeyValueBucket,
    private val work: WorkSource,
) : KeyValueBucket {
    override suspend fun get(key: String) = work.awaiting("kv get $name $key") { bucket.get(key) }

    override suspend fun create(
        key: String,
        value: ByteArray,
        ttl: Duration,
    ) = work.awaiting("kv create $name $key") { bucket.create(key, value, ttl) }

    override suspend fun update(
        key: String,
        value: ByteArray,
        ttl: Duration,
        revision: Long,
    ) = work.awaiting("kv update $name $key") { bucket.update(key, value, ttl, revision) }

    /** Counts starting the watch, as a subscribe is counted; the changes it follows afterwards are no request. */
    override suspend fun watch(filter: String) = work.awaiting("kv watch $name $filter") { bucket.watch(filter) }
}

private class CountedSharedArtifacts(
    private val access: SharedArtifactAccess,
    private val work: WorkSource,
) : SharedArtifactAccess {
    override suspend fun metadata(digest: ArtifactDigest): BlobResult<BlobMetadata> =
        work.awaiting("blob metadata ${digest.value}") { access.metadata(digest) }

    override suspend fun fetch(digest: ArtifactDigest): BlobResult<ByteArray> =
        work.awaiting("blob fetch ${digest.value}") {
            access.fetch(digest)
        }

    override suspend fun store(
        expected: BlobMetadata,
        content: ByteArray,
    ): StoreResult = work.awaiting("blob store ${expected.digest.value}") { access.store(expected, content) }

    override suspend fun publish(command: PublishSharedArtifact): PublishResult =
        work.awaiting("shared artifact publish ${command.id.value}") { access.publish(command) }

    override suspend fun delete(
        id: SharedArtifactId,
        expectedRevision: SharedArtifactRevision,
        provenance: SharedArtifactProvenance,
    ): PublishResult = work.awaiting("shared artifact delete ${id.value}") { access.delete(id, expectedRevision, provenance) }

    override suspend fun catalog(): SharedArtifactCatalog = work.awaiting("shared artifact catalog") { access.catalog() }
}
