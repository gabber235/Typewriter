package com.typewritermc.engine.stored

import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.EngineChangedAddress
import com.typewritermc.protocol.transport.generated.engineChanged
import com.typewritermc.protocol.transport.generated.storedCommit
import com.typewritermc.protocol.transport.generated.storedFollow
import com.typewritermc.protocol.transport.generated.storedPurge
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Refused
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.CommitStoredResponse
import skirout.editor.v1.stored.FollowStoredRequest
import skirout.editor.v1.stored.FollowStoredResponse
import skirout.editor.v1.stored.PurgeKind
import skirout.editor.v1.stored.PurgeStoredRequest
import skirout.editor.v1.stored.PurgeStoredResponse
import skirout.editor.v1.stored.StoredDecision
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredOutcome
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.type_catalog.DataValue
import java.util.UUID
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration.Companion.seconds
import skirout.editor.v1.stored.StoredBatch as WireStoredBatch

/** Union of demanded row queries and owners whose current lifetime must be known to submit a write. */
data class StoredDemand(
    val places: Set<StoredPlace> = emptySet(),
    val owners: Set<DataValue> = emptySet(),
)

data class StoredView(
    val values: Map<StoredPlace, DataValue>,
    val lifetimes: Map<DataValue, String>,
    val through: Long,
    val ready: Boolean,
    val demand: StoredDemand = StoredDemand(),
    val pending: Set<StoredPlace> = emptySet(),
    /** The last change of the realm this covers. */
    val seen: Long = 0,
)

/** What the realm holds now, with the [outcomes] it covers that were not told before. */
data class StoredUpdate(
    val view: StoredView,
    val outcomes: List<StoredOutcome> = emptyList(),
)

/**
 * Typed broker boundary. It never interprets a missing reply as a refused transaction. It sends as the service of
 * [address], which the broker proves, and the realm lets only the service that runs [engine] use that name.
 */
class NatsStoredTransport(
    private val communicator: Communicator,
    private val address: RealmServiceRouteScope,
    private val engine: String,
) : StoredCommitTransport {
    private val realm = RealmRouteScope(organizationId = address.organizationId, realmId = address.realmId)

    override suspend fun commit(
        id: SubmissionId,
        payload: ByteArray,
    ): Attempt {
        val call =
            StoredSubmission.serializer.fromBytes(payload.toByteString()).copy(
                engine = engine,
                epoch = id.epoch.toString(),
                sequence = id.sequence,
            )
        return when (val result = communicator.request(address.storedCommit, address, call)) {
            is CommunicationResult.Failure -> {
                throw StoredUnavailable("Stored commit transport failed", result.error.cause)
            }

            is CommunicationResult.Success -> {
                when (val response = result.value) {
                    is CommitStoredResponse.DecidedWrapper -> {
                        when (val decision = response.value) {
                            StoredDecision.COMMITTED -> Committed
                            is StoredDecision.RefusedWrapper -> Refused(decision.value)
                            is StoredDecision.KeptWrapper -> Kept(decision.value.associate { it.name to it.value })
                            else -> error("Unknown stored decision")
                        }
                    }

                    else -> {
                        throw StoredUnavailable("Stored commit is unavailable")
                    }
                }
            }
        }
    }

    suspend fun purge(
        lifetime: StoredLifetime,
        kind: PurgeKind,
    ): Decision =
        when (val result = communicator.request(address.storedPurge, address, PurgeStoredRequest(lifetime = lifetime, kind = kind))) {
            is CommunicationResult.Failure -> {
                throw StoredUnavailable("Stored purge transport failed", result.error.cause)
            }

            is CommunicationResult.Success -> {
                result.value.decision()
            }
        }

    /** Each demand change installs a new complete snapshot while pushes remain subscribed. */
    fun follow(
        epoch: UUID,
        demand: StateFlow<StoredDemand>,
    ): Flow<StoredUpdate> =
        channelFlow {
            val state = StoredFollow<FollowKey, FollowValue>(accepts = ::matches)
            val changed = Channel<Unit>(Channel.CONFLATED)
            val contract = realm.engineChanged(engine)
            val router =
                communicator.createRouter(
                    communicatorRoutes {
                        eventAt(contract, EngineChangedAddress(realm, engine), parallelism = 1) { event ->
                            if (event.event.engineEpoch == epoch.toString()) {
                                state.push(event.event.toBatch(), System.nanoTime())
                                changed.trySend(Unit)
                            }
                        }
                    },
                    this,
                )
            var primary: Throwable? = null
            try {
                router.start().requireStarted()
                demand.collectLatest { wanted -> followDemand(epoch, wanted, state, changed) { send(it) } }
            } catch (
                @Suppress("TooGenericExceptionCaught") failure: Throwable,
            ) {
                primary = failure
                throw failure
            } finally {
                try {
                    withContext(NonCancellable) {
                        val result = router.stop()
                        if (result is RouterResult.Failure) throw StoredUnavailable("Stored follow unsubscribe failed", result.error.cause)
                    }
                } catch (
                    @Suppress("TooGenericExceptionCaught") cleanup: Exception,
                ) {
                    val original = primary
                    if (original == null) throw cleanup
                    if (original !== cleanup) original.addSuppressed(cleanup)
                } finally {
                    changed.close()
                }
            }
        }.distinctUntilChanged()

    private suspend fun followDemand(
        epoch: UUID,
        wanted: StoredDemand,
        state: StoredFollow<FollowKey, FollowValue>,
        changed: Channel<Unit>,
        emit: suspend (StoredUpdate) -> Unit,
    ) {
        val keys = wanted.places.mapTo(linkedSetOf<FollowKey>()) { FollowKey.Row(it) }
        wanted.owners.mapTo(keys) { FollowKey.Owner(it) }
        while (currentCoroutineContext().isActive) {
            val request = state.begin(keys)
            emit(state.update())
            try {
                val batch = snapshot(epoch, wanted)
                if (!state.install(request, batch.toSnapshot(), System.nanoTime())) {
                    retryFollow()
                    continue
                }
                emit(state.update())
                followChanges(state, changed, emit)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (
                @Suppress("TooGenericExceptionCaught") failure: Exception,
            ) {
                Logger.getLogger(NatsStoredTransport::class.java.name).log(Level.FINE, "Stored follow awaits a fresh snapshot", failure)
                state.invalidate()
                emit(state.update())
            }
            if (!state.ready) retryFollow()
        }
    }

    private suspend fun snapshot(
        epoch: UUID,
        wanted: StoredDemand,
    ): WireStoredBatch {
        val result =
            communicator.request(
                address.storedFollow,
                address,
                FollowStoredRequest(
                    engine = engine,
                    epoch = epoch.toString(),
                    demand = wanted.places.toList(),
                    owners = wanted.owners.toList(),
                ),
            )
        val batch =
            when (result) {
                is CommunicationResult.Failure -> {
                    throw result.error.cause ?: IllegalStateException("Stored follow transport failed")
                }

                is CommunicationResult.Success -> {
                    (result.value as? FollowStoredResponse.SnapshotWrapper)?.value
                        ?: throw StoredUnavailable("Stored follow is unavailable")
                }
            }
        check(batch.engineEpoch == epoch.toString()) { "The stored snapshot belongs to another engine lifetime" }
        return batch
    }

    private suspend fun followChanges(
        state: StoredFollow<FollowKey, FollowValue>,
        changed: Channel<Unit>,
        emit: suspend (StoredUpdate) -> Unit,
    ) {
        val renewedAt = System.nanoTime()
        while (state.ready && currentCoroutineContext().isActive && System.nanoTime() - renewedAt < 20.seconds.inWholeNanoseconds) {
            // A periodic heartbeat check owns no player work while the stream is idle.
            @Suppress("ForbiddenMethodCall/engineWaits")
            withTimeoutOrNull(1.seconds) { changed.receive() }
            state.checkHeartbeat(System.nanoTime())
            emit(state.update())
        }
    }

    @Suppress("ForbiddenMethodCall/engineWaits")
    private suspend fun retryFollow() = delay(1.seconds)
}

private sealed interface FollowKey {
    data class Row(
        val place: StoredPlace,
    ) : FollowKey

    data class Owner(
        val owner: DataValue,
    ) : FollowKey
}

private sealed interface FollowValue {
    data object Pending : FollowValue

    data class Row(
        val value: DataValue,
    ) : FollowValue

    data class Lifetime(
        val token: String,
    ) : FollowValue
}

private fun matches(
    demand: Set<FollowKey>,
    key: FollowKey,
): Boolean =
    demand.any { query ->
        when {
            query is FollowKey.Owner && key is FollowKey.Owner -> {
                query == key
            }

            query is FollowKey.Row && key is FollowKey.Row -> {
                reaches(query.place, key.place)
            }

            else -> {
                false
            }
        }
    }

private fun WireStoredBatch.items(): Map<FollowKey, FollowValue?> =
    buildMap {
        changes.forEach { row ->
            put(FollowKey.Row(row.place), if (row.pending) FollowValue.Pending else row.value?.let(FollowValue::Row))
        }
        lifetimes.forEach { put(FollowKey.Owner(it.owner), FollowValue.Lifetime(it.token)) }
    }

private fun WireStoredBatch.toBatch() = StoredBatch(UUID.fromString(stream), sequence, items(), decidedThrough, outcomes, seen)

private fun WireStoredBatch.toSnapshot() =
    StoredSnapshot(
        UUID.fromString(stream),
        sequence,
        items().mapNotNull { (key, value) -> value?.let { key to it } }.toMap(),
        decidedThrough,
        seen,
    )

private fun StoredFollow<FollowKey, FollowValue>.update(): StoredUpdate = synchronized(this) { StoredUpdate(view(), takeOutcomes()) }

private fun StoredFollow<FollowKey, FollowValue>.view(): StoredView =
    synchronized(this) {
        val current = values
        StoredView(
            current
                .mapNotNull { (key, value) ->
                    if (key is FollowKey.Row && value is FollowValue.Row) key.place to value.value else null
                }.toMap(),
            current
                .mapNotNull { (key, value) ->
                    if (key is FollowKey.Owner && value is FollowValue.Lifetime) key.owner to value.token else null
                }.toMap(),
            coveredThrough,
            ready,
            demand =
                StoredDemand(
                    coveredDemand.filterIsInstance<FollowKey.Row>().mapTo(linkedSetOf()) { it.place },
                    coveredDemand.filterIsInstance<FollowKey.Owner>().mapTo(linkedSetOf()) { it.owner },
                ),
            pending =
                current.mapNotNullTo(linkedSetOf()) { (key, value) ->
                    if (key is FollowKey.Row && value == FollowValue.Pending) key.place else null
                },
            seen = coveredSeen,
        )
    }

private fun RouterResult.requireStarted() {
    if (this is RouterResult.Failure) throw IllegalStateException("Stored follow subscribe failed", error.cause)
}

/** What the engine tells whoever asked for a purge. A reset that is blocked changed nothing, so it is refused by all that blocks it. */
internal fun PurgeStoredResponse.decision(): Decision =
    when (this) {
        is PurgeStoredResponse.PurgedWrapper -> Committed
        is PurgeStoredResponse.BlockedWrapper -> Refused(value.map { it.message }.distinct().joinToString("; "))
        is PurgeStoredResponse.RefusedWrapper -> Refused(value)
        PurgeStoredResponse.STALE_ERROR -> Refused("The stored owner lifetime changed")
        else -> throw StoredUnavailable("Stored purge is unavailable")
    }
