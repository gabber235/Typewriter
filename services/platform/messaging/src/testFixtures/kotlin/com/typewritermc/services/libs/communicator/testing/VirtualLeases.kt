package com.typewritermc.services.libs.communicator.testing

import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueRead
import com.typewritermc.services.libs.communicator.kv.KeyValueWrite
import com.typewritermc.services.libs.communicator.kv.LeaseChange
import com.typewritermc.services.libs.communicator.kv.LeaseCodec
import com.typewritermc.services.libs.communicator.kv.LeaseEntry
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.services.libs.communicator.kv.LeaseState
import com.typewritermc.services.libs.communicator.kv.LeaseStore
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.services.libs.communicator.kv.follow
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration

/**
 * Holders of leases on one memory [store] on the virtual time of [scope], with short timings: refresh every 300 ms,
 * live 2 s, a vacancy of 1 s, a retry after 100 ms, and a claim more than 1 s ahead reported. Every holder reaches the
 * store through its own [ScriptedBuckets], so a test decides the fate of each request, and reads time from its own
 * clock, which may run ahead of the others.
 */
class VirtualLeases(
    scope: TestScope,
    val timings: LeaseTimings = SHORT,
) {
    val store = KeyValueStore.Memory(scope)

    /** The telemetry every holder reports to. */
    val telemetry = TelemetryTestHarness.create()

    /** Creates the bucket holders lease their keys in, as its owner does; until then every holder finds it missing. */
    suspend fun createBucket() = store.createBucket(KeyValueBucketDeclaration(BUCKET, MARKER_TTL))

    /** Starts holder [id] with its own way to the store, its clock [ahead] of the store's. */
    suspend fun holder(
        id: String,
        ahead: Duration = Duration.ZERO,
    ): LeaseHolder {
        val buckets = store.connect()
        val recording = ContextRecordingBuckets(buckets, CoroutineName)
        val clock = store.clock(ahead)
        var claims = 0
        val leases =
            Leases(
                holder = id,
                store = LeaseStore(MutableStateFlow(recording), BUCKET, TextLeaseCodec),
                timings = timings,
                activation = "$id run",
                parent = store.scope,
                clock = clock,
                openTelemetry = telemetry.openTelemetry,
                ids = { "$id claim ${++claims}" },
            )
        return LeaseHolder(id, leases, buckets, recording, clock, store.scope)
    }

    /** Starts a reader of the bucket, holding no key, with its own way to the store. */
    suspend fun reader(): LeaseReader {
        val buckets = store.connect()
        return LeaseReader(LeaseStore(MutableStateFlow(buckets), BUCKET, TextLeaseCodec), buckets, store.scope, timings)
    }

    /** The live entry of [key], or null when there is none or no holder could read it. */
    suspend fun entry(key: String): LeaseEntry<String, String>? = store.read(key, BUCKET)?.let(TextLeaseCodec::decode)

    /** Writes [value] under [key] with [ttl], as a writer outside the holders would. */
    suspend fun write(
        key: String,
        value: ByteArray,
        ttl: Duration,
    ) = store.write(key, value, ttl, BUCKET)

    companion object {
        val SHORT: LeaseTimings =
            LeaseTimings(refresh = 300.milliseconds, ttl = 2.seconds, vacancy = 1.seconds, retry = 100.milliseconds, skew = 1.seconds)

        /** The bucket holders lease their keys in. */
        const val BUCKET: String = "leases"

        /** How long an expired key of the bucket leaves its marker. */
        val MARKER_TTL: Duration = 1.seconds
    }
}

/**
 * One holder of a [VirtualLeases]; [buckets] is its way to the store and [clock] its own clock. Its [writes] name the
 * coroutine that made each, so a test sees which call's context a write ran in.
 */
class LeaseHolder(
    val id: String,
    val leases: Leases<String, String>,
    val buckets: ScriptedBuckets,
    private val recording: ContextRecordingBuckets<CoroutineName>,
    private val clock: Clock,
    private val scope: CoroutineScope,
) {
    /** Every create and update this holder made so far, with the name of the coroutine that made it. */
    val writes: List<ContextWrite<CoroutineName>> get() = recording.writes

    /** Claims [key] now on this holder's clock in [context], keeping the value the key kept before, else [value]. */
    fun claim(
        key: String,
        value: String = "first",
        context: CoroutineContext = EmptyCoroutineContext,
    ) = leases.claim(key, clock.instant(), context) { previous -> (previous as? LeasePrevious.Kept)?.value ?: value }

    /** Releases [key] in [context]. */
    fun release(
        key: String,
        context: CoroutineContext = EmptyCoroutineContext,
    ) = leases.release(key, context)

    /** The holder stops as a crash would: no further write. */
    fun crash() = leases.close()

    /** Follows the keys under [filters] through this holder's leases, so what it follows also tells its claims. */
    fun follow(vararg filters: String): Following = following(scope, filters.toSet()) { leases.follow(it) }
}

/** A reader of a [VirtualLeases] bucket that holds no key; [buckets] is its way to the store. */
class LeaseReader(
    private val store: LeaseStore<String, String>,
    val buckets: ScriptedBuckets,
    private val scope: CoroutineScope,
    private val timings: LeaseTimings,
) {
    /** Follows the keys under [filters]. */
    fun follow(vararg filters: String): Following = following(scope, filters.toSet()) { store.follow(it, timings.retry) }
}

/**
 * A follow a test started: [filters] is what it follows now, and the test changes it; [changes] is everything it
 * reported so far.
 */
class Following internal constructor(
    val filters: MutableStateFlow<Set<String>>,
    private val recorded: MutableList<LeaseChange<String, String>>,
    private val job: Job,
) {
    /** Every change reported so far, in order. */
    val changes: List<LeaseChange<String, String>> get() = synchronized(recorded) { recorded.toList() }

    /** The changes reported after the first [count]. */
    fun since(count: Int): List<LeaseChange<String, String>> = changes.drop(count)

    /** Stops following. */
    fun stop() = job.cancel()
}

private fun following(
    scope: CoroutineScope,
    initial: Set<String>,
    follow: (Flow<Set<String>>) -> Flow<LeaseChange<String, String>>,
): Following {
    val filters = MutableStateFlow(initial)
    val recorded = mutableListOf<LeaseChange<String, String>>()
    val job = scope.launch { follow(filters).collect { synchronized(recorded) { recorded += it } } }
    return Following(filters, recorded, job)
}

/** A lease entry as text, `held|holder|claimed|activation|claim|value` or `vacant|last holder|value`; anything else reads as no entry. */
object TextLeaseCodec : LeaseCodec<String, String> {
    override fun encode(entry: LeaseEntry<String, String>): ByteArray =
        when (val state = entry.state) {
            is LeaseState.Held -> "held|${state.holder}|${state.claimed}|${state.activation}|${state.claim}|${entry.value}"
            is LeaseState.Vacant -> "vacant|${state.last}|${entry.value}"
        }.encodeToByteArray()

    override fun decode(bytes: ByteArray): LeaseEntry<String, String>? {
        val parts = bytes.decodeToString().split('|')
        return when {
            parts.size == 6 && parts[0] == "held" -> {
                val claimed = runCatching { Instant.parse(parts[2]) }.getOrNull() ?: return null
                LeaseEntry(LeaseState.Held(parts[1], claimed, parts[3], parts[4]), parts[5])
            }

            parts.size == 3 && parts[0] == "vacant" -> {
                LeaseEntry(LeaseState.Vacant(parts[1]), parts[2])
            }

            else -> {
                null
            }
        }
    }
}
