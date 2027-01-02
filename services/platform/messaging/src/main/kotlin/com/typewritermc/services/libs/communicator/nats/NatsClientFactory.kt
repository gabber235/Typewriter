package com.typewritermc.services.libs.communicator.nats

import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.services.libs.communicator.transport.Payload
import io.natskt.NatsClient
import io.natskt.api.AuthPayload
import io.natskt.api.ConnectionClosedException
import io.natskt.api.ConnectionPhase
import io.natskt.api.Credentials
import io.natskt.api.Message
import io.natskt.api.Subscription
import io.natskt.jetstream.api.kv.KeyValueBucket
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration.Companion.seconds

internal data class NatsClientMessage(
    val subject: String,
    val payload: Payload?,
    val headers: Map<String, List<String>>?,
    val replyTo: String?,
    val status: Int?,
    val statusDescription: String?,
)

internal interface NatsClientSubscription {
    val messages: Flow<NatsClientMessage>
    val isActive: StateFlow<Boolean>

    suspend fun unsubscribe()
}

internal enum class NatsClientConnectivity { Disconnected, Connecting, Connected }

/**
 * Isolates the vendor NATS client behind the operations needed by lifecycle and transport adapters.
 *
 * Subscriptions and connectivity remain observable for deterministic tests. The connection owner drives drain and
 * disconnect; transport callers borrow this adapter.
 */
internal interface NatsClientAdapter {
    val connectivity: StateFlow<NatsClientConnectivity>

    suspend fun connect(): Result<Unit>

    suspend fun disconnect()

    suspend fun drain(timeout: kotlin.time.Duration)

    /** Returns once the server has processed every operation this client wrote before the call. */
    suspend fun flush()

    suspend fun publish(message: NatsClientMessage)

    suspend fun subscribe(
        subject: String,
        queueGroup: String?,
    ): NatsClientSubscription

    /** JetStream over this client, for key value buckets. */
    val jetStream: io.natskt.jetstream.api.JetStreamClient

    /**
     * The one handle this client keeps for the bucket [opened] names: the first one opened. A handle that reads holds a
     * reply subscription until it is closed, so a handle for each request would add a subscription for each request.
     * natskt subscribes the handle again when this client reconnects, and it ends with this client.
     */
    fun shared(opened: KeyValueBucket): KeyValueBucket
}

/**
 * Constructs an unconnected client using explicit configuration and challenge authentication.
 *
 * Authentication can be invoked during connection or reconnection. Ownership transfers to [NatsConnection] after
 * construction.
 */
internal fun interface NatsClientFactory {
    fun create(
        configuration: NatsConnectionConfiguration,
        authentication: suspend (Boolean, suspend (String) -> String?) -> NatsAuthentication,
    ): NatsClientAdapter
}

internal object DefaultNatsClientFactory : NatsClientFactory {
    override fun create(
        configuration: NatsConnectionConfiguration,
        authentication: suspend (Boolean, suspend (String) -> String?) -> NatsAuthentication,
    ): NatsClientAdapter {
        val client =
            NatsClient {
                server = configuration.serverUrl
                name = configuration.clientName
                inboxPrefix = configuration.inboxPrefix
                connectTimeout = configuration.normalizedConnectTimeout
                maxReconnects = configuration.natsMaxConnectionAttempts
                reconnectDebounce = configuration.normalizedReconnectDelay
                this.authentication =
                    Credentials.Custom { info ->
                        val auth = authentication(info.nonce != null) { seed -> signNonce(seed, info) }
                        AuthPayload(auth.authToken, auth.username, auth.password, auth.jwt, auth.signature, auth.nkey)
                    }
            }
        return RealNatsClientAdapter(client)
    }
}

internal class RealNatsClientAdapter(
    private val client: io.natskt.api.NatsClient,
) : NatsClientAdapter {
    private val clientScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    override val connectivity: StateFlow<NatsClientConnectivity> =
        client.connectionState
            .map { state ->
                when (state.phase) {
                    ConnectionPhase.Connected, ConnectionPhase.Draining, ConnectionPhase.LameDuck -> NatsClientConnectivity.Connected
                    ConnectionPhase.Connecting -> NatsClientConnectivity.Connecting
                    else -> NatsClientConnectivity.Disconnected
                }
            }.stateIn(clientScope, SharingStarted.Eagerly, NatsClientConnectivity.Disconnected)

    override val jetStream: io.natskt.jetstream.api.JetStreamClient by lazy { io.natskt.jetstream.JetStreamClient(client) }

    private val buckets = ConcurrentHashMap<String, KeyValueBucket>()

    override fun shared(opened: KeyValueBucket): KeyValueBucket = buckets.putIfAbsent(opened.name, opened) ?: opened

    /**
     * Returns once [connectivity] reports the new connection. natskt resolves its connect before its connection state
     * says so, because that state reaches collectors through its own coroutines; a caller that used the connection
     * right away would otherwise find it disconnected.
     */
    override suspend fun connect(): Result<Unit> {
        val connected = client.connect()
        if (connected.isFailure) return connected
        val reported = withTimeoutOrNull(ROUND_TRIP_TIMEOUT) { connectivity.first { it == NatsClientConnectivity.Connected } }
        return if (reported != null) {
            connected
        } else {
            Result.failure(IllegalStateException("The NATS client did not report its connection within $ROUND_TRIP_TIMEOUT"))
        }
    }

    /**
     * Set once this client's owner drains or disconnects it; a subscription that natskt then ends with a
     * [ConnectionClosedException] was closed on purpose, so it completes instead of failing.
     */
    @Volatile
    private var closing = false

    override suspend fun disconnect() {
        closing = true
        try {
            client.disconnect()
        } finally {
            clientScope.cancel()
        }
    }

    override suspend fun drain(timeout: kotlin.time.Duration) {
        closing = true
        client.drain(timeout)
    }

    /**
     * Sends a PING and waits for its PONG. The broker handles one connection's operations in order, so the PONG proves
     * it processed every SUB this connection sent before; writing the buffer alone does not. It does not prove that the
     * broker accepted them: a SUB refused for its permissions is answered by the same PONG. Fails with a
     * [ConnectionClosedException] when the connection ends before the PONG.
     */
    override suspend fun flush() {
        withTimeoutOrNull(ROUND_TRIP_TIMEOUT) { client.roundTrip() }
            ?: throw IllegalStateException("The NATS server did not answer a PING within $ROUND_TRIP_TIMEOUT")
    }

    override suspend fun publish(message: NatsClientMessage) {
        client.publish(message.subject, message.payload?.toByteArray(), message.headers, message.replyTo)
    }

    override suspend fun subscribe(
        subject: String,
        queueGroup: String?,
    ): NatsClientSubscription {
        // An eager subscribe returns an active subscription. Nothing may suspend between it and the return: a caller
        // cancelled there would never receive the subscription, so nobody could end it.
        val subscription = client.subscribe(subject, queueGroup, eager = true, unsubscribeOnLastCollector = false)
        return RealNatsClientSubscription(subscription, clientScope) { closing }
    }
}

private val ROUND_TRIP_TIMEOUT = 5.seconds

/**
 * A vendor subscription whose messages are buffered from the moment it exists.
 *
 * The vendor hands messages to a shared flow without replay, which drops every message that arrives while nothing
 * collects. A request answered before its caller starts collecting would be lost, so a collector starts here, before
 * the server can deliver anything, and buffers each message until [messages] is collected. It runs unconfined so it
 * is collecting when the constructor returns. A failure of the subscription ends [messages] and never the client's
 * scope, which would report it as uncaught; the messages complete when the subscription ends because its client was
 * [closing] on purpose, and fail with any other cause.
 */
private class RealNatsClientSubscription(
    private val subscription: Subscription,
    scope: CoroutineScope,
    private val closing: () -> Boolean,
) : NatsClientSubscription {
    private val buffered = Channel<NatsClientMessage>(Channel.UNLIMITED)
    private val bridge =
        scope
            .launch(Dispatchers.Unconfined, start = CoroutineStart.UNDISPATCHED) {
                subscription.messages
                    .onEach { buffered.send(it.toAdapterMessage()) }
                    .catch { failure ->
                        failure.rethrowExceptional()
                        buffered.close(failure.takeUnless { it.closedOnPurpose() })
                    }.collect()
            }.apply { invokeOnCompletion { buffered.close() } }

    private fun Throwable.closedOnPurpose() = this is CancellationException || (this is ConnectionClosedException && closing())

    override val messages: Flow<NatsClientMessage> = buffered.receiveAsFlow()
    override val isActive: StateFlow<Boolean> = subscription.isActive

    override suspend fun unsubscribe() {
        try {
            subscription.unsubscribe()
        } finally {
            bridge.cancel()
        }
    }
}

private fun Message.toAdapterMessage() =
    NatsClientMessage(
        subject = subject.raw,
        payload = data?.let(Payload::copyOf),
        headers = headers,
        replyTo = replyTo?.raw,
        status = status,
        statusDescription = statusDescription,
    )
