package com.typewritermc.services.libs.communicator.nats

import com.typewritermc.failures.findExceptional
import com.typewritermc.failures.rethrowExceptional
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicReference

/** Observable lifecycle states of [NatsConnection]. */
enum class NatsConnectionState { Disconnected, Connecting, Connected, Reconnecting, ShuttingDown }

/** Explicit lifecycle operation outcome. */
sealed interface NatsLifecycleResult {
    data object Success : NatsLifecycleResult

    data class Failure(
        val error: NatsLifecycleError,
    ) : NatsLifecycleResult
}

/** Typed connection lifecycle failures. */
sealed interface NatsLifecycleError {
    val cause: Throwable

    data class Configuration(
        override val cause: Throwable,
    ) : NatsLifecycleError

    data class Authentication(
        override val cause: Throwable,
    ) : NatsLifecycleError

    data class Connection(
        override val cause: Throwable,
    ) : NatsLifecycleError

    data class Shutdown(
        override val cause: Throwable,
    ) : NatsLifecycleError
}

/**
 * Owns the NATS client, connectivity monitor, and explicit connection lifecycle.
 *
 * A mutex serializes connect, reconnect, and shutdown. Reconnect constructs a fresh configured client rather than
 * making old subscriptions portable. Exceptional setup failures release constructed clients before escaping.
 * Transport adapters borrow the currently connected client.
 */
class NatsConnection internal constructor(
    private val configurationProvider: NatsConfigurationProvider,
    private val authenticationProvider: NatsAuthenticationProvider,
    private val clientFactory: NatsClientFactory,
) {
    /** Creates a connection using the production NATS.kt client factory. */
    constructor(
        configurationProvider: NatsConfigurationProvider,
        authenticationProvider: NatsAuthenticationProvider,
    ) : this(configurationProvider, authenticationProvider, DefaultNatsClientFactory)

    private val lifecycle = Mutex()
    private val mutableState = MutableStateFlow(NatsConnectionState.Disconnected)
    private var activeClient: NatsClientAdapter? = null
    private var activeConfiguration: NatsConnectionConfiguration? = null
    private var monitorJob: Job? = null
    private var monitorScope: CoroutineScope? = null

    /** Current lifecycle state. */
    val state: StateFlow<NatsConnectionState> = mutableState.asStateFlow()

    private val mutableBreaks = MutableStateFlow(0L)

    /**
     * Counts the times this connection stopped being connected. It only grows, so a watcher that compares it with the
     * count it started at sees every break, also one healed before the watcher looked at [state].
     */
    internal val breaks: StateFlow<Long> = mutableBreaks.asStateFlow()

    private fun moveTo(next: NatsConnectionState) {
        val previous = mutableState.getAndUpdate { next }
        if (previous == NatsConnectionState.Connected && next != NatsConnectionState.Connected) mutableBreaks.update { it + 1 }
    }

    /** Connects a newly configured client and begins monitoring its native connectivity. */
    suspend fun connect(): NatsLifecycleResult =
        lifecycle.withLock {
            check(activeClient == null && mutableState.value == NatsConnectionState.Disconnected) { "NATS connection is already active" }
            connectNew(NatsConnectionState.Connecting)
        }

    /** Deliberately disconnects the old client, discards its subscriptions, and reconnects with freshly loaded providers. */
    suspend fun reconnect(): NatsLifecycleResult =
        lifecycle.withLock {
            val old = activeClient ?: return@withLock connectNew(NatsConnectionState.Reconnecting)
            moveTo(NatsConnectionState.Reconnecting)
            cancelMonitor()
            try {
                old.disconnect()
            } catch (failure: Throwable) {
                try {
                    withContext(NonCancellable) { old.disconnect() }
                } catch (cleanupFailure: Throwable) {
                    throw combineFailures(failure, cleanupFailure)
                } finally {
                    clearConnection()
                }
                failure.findExceptional()?.let { throw it }
                return@withLock NatsLifecycleResult.Failure(NatsLifecycleError.Connection(failure))
            }
            clearConnection()
            connectNew(NatsConnectionState.Reconnecting)
        }

    /** Drains and disconnects the active client. A failed cleanup retains the client for a later shutdown attempt. */
    suspend fun shutdown(): NatsLifecycleResult =
        lifecycle.withLock {
            val client = activeClient ?: return@withLock NatsLifecycleResult.Success
            val timeout = checkNotNull(activeConfiguration).shutdownTimeout
            moveTo(NatsConnectionState.ShuttingDown)
            cancelMonitor()
            var primary: Throwable? = null
            try {
                client.drain(timeout)
            } catch (failure: Throwable) {
                primary = failure
            }
            try {
                withContext(NonCancellable) { client.disconnect() }
                clearConnection()
            } catch (failure: Throwable) {
                primary = combineFailures(primary, failure)
            }
            primary?.let {
                it.findExceptional()?.let { exceptional -> throw exceptional }
                NatsLifecycleResult.Failure(NatsLifecycleError.Shutdown(it))
            } ?: NatsLifecycleResult.Success
        }

    /** JetStream over the connected client, or null while disconnected. */
    internal fun jetStream(): io.natskt.jetstream.api.JetStreamClient? = connectedClient()?.jetStream

    internal fun connectedClient(): NatsClientAdapter? =
        activeClient?.takeIf {
            mutableState.value == NatsConnectionState.Connected && it.connectivity.value == NatsClientConnectivity.Connected
        }

    internal fun connectedInboxPrefix(): String? =
        activeConfiguration
            ?.inboxPrefix
            ?.takeIf { connectedClient() != null }

    private suspend fun connectNew(connectingState: NatsConnectionState): NatsLifecycleResult {
        moveTo(connectingState)
        val configuration =
            try {
                configurationProvider.configuration()
            } catch (failure: Throwable) {
                clearConnection()
                failure.rethrowExceptional()
                return NatsLifecycleResult.Failure(NatsLifecycleError.Configuration(failure))
            }
        val authenticationFailure = AtomicReference<Throwable?>(null)
        val client =
            try {
                clientFactory.create(configuration) { hasNonce, signer ->
                    try {
                        authenticationProvider.authenticate(NatsAuthenticationChallenge(hasNonce, signer))
                    } catch (failure: Throwable) {
                        // The client cancels its own authentication job when a connection attempt times out.
                        if (failure !is CancellationException) authenticationFailure.compareAndSet(null, failure)
                        throw failure
                    }
                }
            } catch (failure: Throwable) {
                clearConnection()
                (authenticationFailure.get() ?: failure).rethrowExceptional()
                return NatsLifecycleResult.Failure(classifyConnectionFailure(failure, authenticationFailure.get()))
            }
        return try {
            client.connect().getOrThrow()
            activeClient = client
            activeConfiguration = configuration
            moveTo(NatsConnectionState.Connected)
            startMonitor(client)
            NatsLifecycleResult.Success
        } catch (failure: Throwable) {
            val original = authenticationFailure.get() ?: failure
            try {
                cleanup(client)
            } catch (cleanupFailure: Throwable) {
                throw combineFailures(original, cleanupFailure)
            }
            original.rethrowExceptional()
            NatsLifecycleResult.Failure(classifyConnectionFailure(failure, authenticationFailure.get()))
        }
    }

    private fun startMonitor(client: NatsClientAdapter) {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        monitorScope = scope
        monitorJob =
            scope.launch(start = CoroutineStart.UNDISPATCHED) {
                client.connectivity.collectLatest { connectivity ->
                    if (activeClient !== client) return@collectLatest
                    moveTo(
                        when (connectivity) {
                            NatsClientConnectivity.Connected -> NatsConnectionState.Connected
                            NatsClientConnectivity.Connecting -> NatsConnectionState.Reconnecting
                            NatsClientConnectivity.Disconnected -> NatsConnectionState.Disconnected
                        },
                    )
                }
            }
    }

    private fun cancelMonitor() {
        monitorJob?.cancel()
        monitorJob = null
        monitorScope?.cancel()
        monitorScope = null
    }

    private fun clearConnection() {
        cancelMonitor()
        activeClient = null
        activeConfiguration = null
        moveTo(NatsConnectionState.Disconnected)
    }

    private suspend fun cleanup(client: NatsClientAdapter) {
        withContext(NonCancellable) {
            try {
                client.disconnect()
            } catch (cleanupFailure: Throwable) {
                cleanupFailure.rethrowExceptional()
            } finally {
                clearConnection()
            }
        }
    }
}

private fun classifyConnectionFailure(
    failure: Throwable,
    authenticationFailure: Throwable?,
): NatsLifecycleError = authenticationFailure?.let(NatsLifecycleError::Authentication) ?: NatsLifecycleError.Connection(failure)

internal fun combineFailures(
    primary: Throwable?,
    cleanup: Throwable,
): Throwable {
    if (primary == null) return cleanup
    val exceptionalCleanup = cleanup.findExceptional()
    if (exceptionalCleanup != null) {
        if (exceptionalCleanup !== primary) exceptionalCleanup.addSuppressed(primary)
        return exceptionalCleanup
    }
    if (cleanup !== primary) primary.addSuppressed(cleanup)
    return primary
}
