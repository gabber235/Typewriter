package com.typewritermc.realm.routes

import com.typewritermc.identity.Engine
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.EngineChangedAddress
import com.typewritermc.protocol.transport.generated.engineChanged
import com.typewritermc.protocol.transport.generated.storedCommit
import com.typewritermc.protocol.transport.generated.storedFollow
import com.typewritermc.protocol.transport.generated.storedPurge
import com.typewritermc.realm.session.EngineOwners
import com.typewritermc.realm.session.Sender
import com.typewritermc.realm.storage.PublishedReader
import com.typewritermc.realm.storage.ResetOutcome
import com.typewritermc.realm.storage.StoredAddress
import com.typewritermc.realm.storage.StoredNotices
import com.typewritermc.realm.storage.StoredQuery
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.realm.storage.StoredStream
import com.typewritermc.realm.storage.StoredSubmission
import com.typewritermc.realm.storage.StoredView
import com.typewritermc.realm.storage.StoredWriter
import com.typewritermc.realm.storage.address
import com.typewritermc.realm.storage.ownerKey
import com.typewritermc.realm.storage.query
import com.typewritermc.realm.storage.reset
import com.typewritermc.realm.storage.wire
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutesBuilder
import com.typewritermc.services.libs.filetransfer.blob.BlobEndpoint
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Local
import com.typewritermc.stored.Refused
import com.typewritermc.stored.WriteRun
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.event.ChainValue
import skirout.editor.v1.stored.CommitStoredResponse
import skirout.editor.v1.stored.FollowStoredRequest
import skirout.editor.v1.stored.FollowStoredResponse
import skirout.editor.v1.stored.KeptByReset
import skirout.editor.v1.stored.PurgeKind
import skirout.editor.v1.stored.PurgeStoredResponse
import skirout.editor.v1.stored.StoredDecision
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeMark
import kotlin.time.TimeSource

internal const val FOREIGN_ENGINE = "Another service runs this engine"

/** The engine renews every twenty seconds. Two missed renewals leave the stream recoverable. */
internal class StoredFollowers<T>(
    private val clock: TimeSource = TimeSource.Monotonic,
) {
    private val leases = mutableMapOf<String, Pair<TimeMark, T>>()

    fun install(
        engine: String,
        follower: T,
    ) {
        leases[engine] = clock.markNow() to follower
    }

    fun of(engine: String): T? = leases[engine]?.second

    fun active(): List<T> {
        leases.values.removeAll { (start, _) -> start.elapsedNow() >= 60.seconds }
        return leases.values.map { it.second }
    }
}

/** One session owns the follower streams. Lost pushes and lost replies are recovered independently. */
@Suppress("LongParameterList") // What one session serves its stored values from.
internal class StoredRoutes(
    private val repository: StoredRepository,
    private val address: RealmRouteScope,
    private val communicator: Communicator,
    scope: CoroutineScope,
    private val owners: EngineOwners,
    storage: BlobEndpoint,
    private val published: PublishedReader,
    private val clock: Clock = Clock.systemUTC(),
    private val evaluate: suspend StoredView.(DataValue, WriteRun, reporter: Engine?) -> Unit,
) {
    private val writer = StoredWriter(repository)
    private val calls = SubmittedCalls(storage)
    private val changes = Channel<Unit>(Channel.CONFLATED)
    private val mutex = Mutex()
    private val followers = StoredFollowers<Follower>()
    private val updates = scope.launch { repository.updates.collect { changes.trySend(Unit) } }
    private val outcomes =
        scope.launch {
            repository.outcomes.collect { outcome ->
                mutex.withLock { followers.active().forEach { it.notices.offer(outcome) } }
                changes.trySend(Unit)
            }
        }

    private inner class Follower(
        request: FollowStoredRequest,
        previous: Follower?,
    ) {
        val engine = request.engine
        val origin = origin(engine, request.epoch)
        val owners = request.owners.map { it.ownerKey() }.toSet()
        val queries =
            request.demand.map { it.query() }

        fun read() = repository.follow(origin, queries, owners)

        private val first = read()
        val stream = StoredStream(request.epoch, first)
        val notices: StoredNotices =
            previous?.takeIf { it.origin == origin }?.notices?.renew(owners, first.sequence)
                ?: StoredNotices(owners, first.sequence)
    }

    private val sending =
        scope.launch {
            while (isActive) {
                withTimeoutOrNull(5.seconds) { changes.receive() }
                val current = mutex.withLock { followers.active() }
                current.forEach { send(it) }
            }
        }

    /** Holds off a renewal, so what is told on this stream never arrives after the engine moved to the next one. */
    private suspend fun send(follower: Follower) =
        mutex.withLock {
            if (followers.of(follower.engine) !== follower) return@withLock
            val told = follower.notices.drain()
            val batch = follower.stream.advance(follower.read(), told)
            communicator.publish(address.engineChanged(follower.engine), EngineChangedAddress(address, follower.engine), batch)
        }

    suspend fun close() {
        updates.cancelAndJoin()
        outcomes.cancelAndJoin()
        sending.cancelAndJoin()
        changes.close()
    }

    fun register(builder: CommunicatorRoutesBuilder) =
        with(builder) {
            unary(address.storedFollow) { call ->
                check(owners.sender(call.address.serviceId, call.request.engine) != Sender.Impostor) { FOREIGN_ENGINE }
                val snapshot =
                    mutex.withLock {
                        val follower = Follower(call.request, followers.of(call.request.engine))
                        followers.install(follower.engine, follower)
                        // What the engine's last stream still had to tell goes out on this one, without waiting for a change.
                        changes.trySend(Unit)
                        follower.stream.snapshot()
                    }
                FollowStoredResponse.SnapshotWrapper(snapshot)
            }
            unary(address.storedCommit) { call ->
                val input = call.request
                val sender = owners.sender(call.address.serviceId, input.engine)
                // Nothing is recorded for the engine whose name this is, so its own next write still has its number.
                if (sender == Sender.Impostor) {
                    return@unary CommitStoredResponse.DecidedWrapper(StoredDecision.RefusedWrapper(FOREIGN_ENGINE))
                }
                val reporter = (sender as? Sender.Listed)?.engine
                val submission = StoredSubmission(origin(input.engine, input.epoch), input.sequence)
                val lifetimes = input.lifetimes.associate { it.owner.ownerKey() to it.token }
                require(lifetimes.size == input.lifetimes.size)
                var asked: ReadCall? = null
                val decision =
                    writer.submit(submission, repository.publication(), lifetimes, input.seen) {
                        // Only a write that is still open reads its call, so a decision outlives the bytes of its report.
                        val write =
                            when (val read = asked ?: calls.read(input.call, reporter).also { asked = it }) {
                                is ReadCall.Known -> read.call
                                is ReadCall.Unreadable -> return@submit require(false, read.reason)
                            }
                        // Each attempt decides at its own time, so a retry cannot spend what ran out while it waited. What
                        // it rolls stays what the engine predicted.
                        evaluate(write, WriteRun(input.run, clock.instant()), reporter)
                    }
                CommitStoredResponse.DecidedWrapper(
                    when (decision) {
                        Committed -> StoredDecision.COMMITTED
                        is Refused -> StoredDecision.RefusedWrapper(decision.message)
                        is Kept -> StoredDecision.KeptWrapper(decision.values.map { ChainValue(name = it.key, value = it.value) })
                        is Local -> error("The realm decides every write itself.")
                    },
                )
            }
            unary(address.storedPurge) { call ->
                val input = call.request
                val owner = input.lifetime.owner.ownerKey()
                check(!owners.foreign(call.address.serviceId, owner)) { FOREIGN_ENGINE }
                purge(owner, input.lifetime.token, input.kind)
            }
        }

    private suspend fun purge(
        owner: String,
        lifetime: String,
        kind: PurgeKind,
    ): PurgeStoredResponse {
        val outcome =
            when (kind) {
                is PurgeKind.ResetWrapper -> repository.reset(owner, lifetime, kind.value, WriteRun.first(clock.instant()), published)
                PurgeKind.FORGET -> purged(repository.purge(owner, forget = true, lifetime))
                PurgeKind.WIPE -> purged(repository.purge(owner, forget = false, lifetime))
                else -> error("Unknown purge kind")
            }
        return when (outcome) {
            is ResetOutcome.Done -> {
                PurgeStoredResponse.PurgedWrapper(outcome.kept.wire())
            }

            is ResetOutcome.Blocked -> {
                PurgeStoredResponse.BlockedWrapper(outcome.kept.wire())
            }

            is ResetOutcome.Impossible -> {
                PurgeStoredResponse.RefusedWrapper(outcome.message)
            }

            ResetOutcome.Stale -> {
                PurgeStoredResponse.STALE_ERROR
            }
        }
    }

    private fun Map<StoredAddress, String>.wire() =
        map { (row, message) ->
            KeptByReset(place = row.wire(), message = message)
        }

    private fun purged(done: Boolean): ResetOutcome = if (done) ResetOutcome.Done(emptyMap()) else ResetOutcome.Stale

    private fun origin(
        engine: String,
        epoch: String,
    ): String {
        require(engine.isNotBlank() && epoch.isNotBlank())
        return "${engine.length}:$engine$epoch"
    }
}
