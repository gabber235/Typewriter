package com.typewritermc.engine.session.testing

import com.typewritermc.engine.session.HoldersOf
import com.typewritermc.engine.session.SessionEntry
import com.typewritermc.engine.session.SessionKeeper
import com.typewritermc.engine.session.SessionLeaseCodec
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.engine.session.SessionValue
import com.typewritermc.engine.session.sessionKey
import com.typewritermc.engine.session.sessionLeaseStore
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.events.EnginePart
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.protocol.transport.generated.SessionsBucket
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.LeaseEntry
import com.typewritermc.services.libs.communicator.kv.LeaseState
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.services.libs.communicator.testing.ContextRecordingBuckets
import com.typewritermc.services.libs.communicator.testing.ContextWrite
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.testing.ScriptedBuckets
import com.typewritermc.services.libs.communicator.testing.VirtualLeases
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.flow.MutableStateFlow
import java.time.Instant
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * Engines of one Realm keeping sessions in the Realm's sessions bucket on [store]: in memory on virtual time, where
 * every ordering and timing rule is set up exactly, or on a real nats-server, where the broker decides every expiry and
 * conflict for a story told end to end. Each engine reaches the bucket through its own connection, whose requests a
 * test may hold or fail, and keeps the sessions a test changes in its [HarnessEngine.online]. Closing stops every
 * engine and the store.
 */
class SessionHarness(
    val store: KeyValueStore,
    val timings: SessionTimings = SHORT,
) : AutoCloseable {
    /** The Realm the engines belong to. */
    val realm: String = "realm"

    private val bucket = SessionsBucket.name(realm)
    private val keepers = mutableListOf<SessionKeeper>()
    private val logs = mutableListOf<SessionEventLog>()
    private val ticked = mutableListOf<TickedEvents>()

    /** A Minecraft player's session, of a protagonist whose session id is its UUID. */
    fun player(): Session {
        val uuid = UUID.randomUUID().toString()
        return Session(Protagonist(PrincipalId(PrincipalId.MINECRAFT, uuid)), SessionId(uuid))
    }

    /** Creates the Realm's sessions bucket, as the Realm does when it starts. */
    suspend fun createBucket() = store.createBucket(SessionsBucket.declaration(realm))

    /**
     * Starts engine [id] of the Realm on a connection of its own, already having the sessions in [online], each with the
     * instant it connected.
     */
    suspend fun engine(
        id: String,
        online: Map<Session, Instant> = emptyMap(),
    ): HarnessEngine {
        val buckets = store.connect()
        val recording = ContextRecordingBuckets(buckets, WorkSubjects)
        val sessions = OnlineSet(store.clock(), online)
        return HarnessEngine(EngineId(id), keeper(id, sessions, recording), buckets, sessions, recording)
    }

    /** Starts engine [id] of the Realm keeping the sessions its engine kind has in [online], through [buckets]. */
    suspend fun keeper(
        id: String,
        online: OnlineSessions,
        buckets: KeyValueBuckets? = null,
    ): SessionKeeper {
        val leases =
            Leases(
                holder = EngineId(id),
                store = sessionLeaseStore(MutableStateFlow(buckets ?: store.connect()), realm),
                timings = timings.lease,
                parent = store.scope,
                clock = store.clock(),
            )
        return SessionKeeper(Engine(EngineId(id)), leases, online, store.clock()).also(keepers::add)
    }

    /**
     * Runs an event runtime over [engine]'s keeper that keeps every session event it ran; demand that ended closes after
     * [grace] on the store's time.
     */
    fun events(
        engine: HarnessEngine,
        grace: Duration = DEMAND_GRACE,
    ): SessionEventLog = SessionEventLog(engine, store.scope, grace, store.time).also(logs::add)

    /**
     * The engines [engine] reads as holding [protagonist] now, through the engine graph's [HoldersOf] as its own queries
     * read it: an event runtime over its keeper follows the protagonist's sessions until the follow caught up.
     */
    suspend fun holders(
        engine: HarnessEngine,
        protagonist: Protagonist,
    ): Set<EngineId> =
        SessionEventLog(engine, store.scope, DEMAND_GRACE, store.time).use { log ->
            val graph = log.runtime.graph
            graph.observe(HoldersOf(protagonist)).use {
                // Each read demands the protagonist's follow; one not caught up yet reads as not loaded, never empty.
                store.eventually {
                    val read = runCatching { graph.read(HoldersOf(protagonist)) }
                    read.exceptionOrNull()?.takeUnless { it is NotLoaded }?.let { throw it }
                    read.isSuccess
                }
                graph.read(HoldersOf(protagonist))
            }
        }

    /**
     * Runs an event runtime with ticks over [engine]'s keeper with [parts], as a Paper deployment does: a chain parks
     * until the test ends a tick.
     */
    fun ticked(
        engine: HarnessEngine,
        vararg parts: EnginePart,
    ): TickedEvents = TickedEvents(engine, store.scope, DEMAND_GRACE, store.time, parts.toList()).also(ticked::add)

    /** Stops [engine] and its [log] as a reload does: every write stops and the keys stay. */
    fun stop(
        engine: HarnessEngine,
        log: SessionEventLog? = null,
    ) {
        log?.close()
        engine.keeper.close()
    }

    /** The live entry of [protagonist]'s session [id], or null when there is none or no engine can read it. */
    suspend fun entry(
        protagonist: Protagonist,
        id: SessionId,
    ): SessionEntry? = store.read(sessionKey(protagonist, id), bucket)?.let(SessionLeaseCodec::decode)

    /** [session] connects to [engine]; returns once the bucket names it the holder. */
    suspend fun joined(
        engine: HarnessEngine,
        session: Session,
    ) {
        engine.online.join(session)
        store.eventually { entry(session.protagonist, session.id)?.holder == engine.id }
    }

    /** Writes an empty value no engine can read under [protagonist]'s session [id], as a damaged write would. */
    suspend fun unreadable(
        protagonist: Protagonist,
        id: SessionId,
    ) = store.write(sessionKey(protagonist, id), ByteArray(0), timings.lease.ttl, bucket)

    /** Writes the first half of a real session entry under [protagonist]'s session [id], as a cut off write would. */
    suspend fun truncated(
        protagonist: Protagonist,
        id: SessionId,
    ) {
        val whole =
            SessionLeaseCodec.encode(
                LeaseEntry(LeaseState.Held(EngineId("engine-gone"), Instant.EPOCH), SessionValue(protagonist, Instant.EPOCH)),
            )
        store.write(sessionKey(protagonist, id), whole.copyOf(whole.size / 2), timings.lease.ttl, bucket)
    }

    /** The messaging of a new client of the store's broker, as a host lends it to its runtimes. */
    suspend fun messaging(): HostedMessagingSession =
        HostedMessagingSession(
            id = 1,
            organizationId = ORGANIZATION,
            communicator =
                Communicator(
                    store.transport(),
                    OpenTelemetry.noop().serviceTelemetry("session harness"),
                    ContextPropagators.noop(),
                ),
            buckets = store.connect(),
        )

    override fun close() {
        logs.forEach { it.close() }
        ticked.forEach { it.close() }
        keepers.forEach { it.close() }
        store.close()
    }

    companion object {
        /** The organization the harness's Realm belongs to. */
        const val ORGANIZATION: String = "organization"

        /** How long a harness engine's demand outlives its last reader. */
        val DEMAND_GRACE: Duration = 2.seconds

        /** The leases' short timings, for virtual time: refresh every 300 ms, live 2 s, a vacancy of 1 s. */
        val SHORT: SessionTimings = SessionTimings(VirtualLeases.SHORT)

        /**
         * For stories on a real broker: keys live minutes, so whatever must still be there is, while a vacancy of 1 s
         * lets what must end end soon.
         */
        val BROKER: SessionTimings =
            SessionTimings(LeaseTimings(refresh = 1.seconds, ttl = 5.minutes, vacancy = 1.seconds, retry = 100.milliseconds))
    }
}

/** One engine of a [SessionHarness]; [buckets] is its way to the sessions bucket and [online] the sessions it has. */
class HarnessEngine(
    val id: EngineId,
    val keeper: SessionKeeper,
    val buckets: ScriptedBuckets,
    val online: OnlineSet,
    private val recording: ContextRecordingBuckets<WorkSubjects>,
) {
    /** Every session write of this engine so far, with the work subjects it ran for. */
    val writes: List<ContextWrite<WorkSubjects>> get() = recording.writes
}
