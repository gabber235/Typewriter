package com.typewritermc.services.libs.communicator.testing

import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueRead
import com.typewritermc.services.libs.communicator.kv.KeyValueWrite
import com.typewritermc.services.libs.communicator.kv.LeaseCodec
import com.typewritermc.services.libs.communicator.kv.LeaseEntry
import com.typewritermc.services.libs.communicator.kv.LeaseState
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration

/**
 * One key value store in memory on the virtual time of [scope], for the holders a test starts on it. Every holder
 * reaches the store through its own [ScriptedBuckets], so a test decides the fate of each request, and reads time from
 * its own clock, which may run ahead of the others. Nothing waits on wall clock time: [advance] moves every clock,
 * every refresh and every expiry together, and [settle] runs what is due now.
 */
class VirtualKeyValue(
    private val scope: TestScope,
) {
    /** The store every holder reaches. */
    val store: KeyValueBuckets = MemoryKeyValueBuckets { scope.testScheduler.currentTime.milliseconds }

    /** The telemetry every holder reports to. */
    val telemetry = TelemetryTestHarness.create()

    /** Creates [name], as its owner does; until then every holder finds it missing. */
    suspend fun createBucket(name: String = BUCKET) {
        check(store.ensure(KeyValueBucketDeclaration(name, markerTtl = 1.seconds)) is KeyValueOpen.Opened)
    }

    /** A clock on the store's virtual time, [ahead] of the store's own. */
    fun clock(ahead: Duration = Duration.ZERO): Clock = VirtualClock(ahead)

    /** The raw value under [key] in [bucket], or null when no live entry is there. */
    suspend fun read(
        key: String,
        bucket: String = BUCKET,
    ): ByteArray? {
        val opened = store.open(bucket) as? KeyValueOpen.Opened ?: return null
        return (opened.bucket.get(key) as? KeyValueRead.Found)?.entry?.value
    }

    /** Writes [value] under [key] of [bucket] with [ttl], as a writer outside the holders would. */
    suspend fun write(
        key: String,
        value: ByteArray,
        ttl: Duration,
        bucket: String = BUCKET,
    ) {
        val opened = store.open(bucket) as KeyValueOpen.Opened
        check(opened.bucket.create(key, value, ttl) is KeyValueWrite.Written)
    }

    /** Lets [time] pass for every holder and runs everything due by then. */
    fun advance(time: Duration) {
        scope.testScheduler.advanceTimeBy(time.inWholeMilliseconds)
        scope.runCurrent()
    }

    /** Runs everything due now, without letting time pass. */
    fun settle() = scope.runCurrent()

    private inner class VirtualClock(
        private val ahead: Duration,
    ) : Clock() {
        override fun getZone() = ZoneOffset.UTC

        override fun withZone(zone: java.time.ZoneId?): Clock = this

        override fun instant(): Instant = START.plusMillis(scope.testScheduler.currentTime).plus(ahead.toJavaDuration())
    }

    companion object {
        /** The bucket holders lease their keys in unless a test names another. */
        const val BUCKET: String = "leases"

        /** Where every virtual clock starts. */
        val START: Instant = Instant.parse("2026-01-01T00:00:00Z")
    }
}

/**
 * Holders of leases on one [VirtualKeyValue], with short timings: refresh every 300 ms, live 2 s, a vacancy of 1 s, a
 * retry after 100 ms, and a claim more than 1 s ahead reported.
 */
class VirtualLeases(
    private val scope: TestScope,
    val timings: LeaseTimings = SHORT,
) {
    val keyValue = VirtualKeyValue(scope)

    /** Starts holder [id] with its own way to the store, its clock [ahead] of the store's. */
    fun holder(
        id: String,
        ahead: Duration = Duration.ZERO,
    ): LeaseHolder {
        val buckets = ScriptedBuckets(keyValue.store)
        val clock = keyValue.clock(ahead)
        val leases =
            Leases(
                holder = id,
                buckets = MutableStateFlow(buckets),
                bucketName = VirtualKeyValue.BUCKET,
                codec = TextLeaseCodec,
                timings = timings,
                parent = scope.backgroundScope,
                clock = clock,
                openTelemetry = keyValue.telemetry.openTelemetry,
            )
        return LeaseHolder(id, leases, buckets, clock)
    }

    /** The live entry of [key], or null when there is none or no holder could read it. */
    suspend fun entry(key: String): LeaseEntry<String, String>? = keyValue.read(key)?.let(TextLeaseCodec::decode)

    companion object {
        val SHORT: LeaseTimings =
            LeaseTimings(refresh = 300.milliseconds, ttl = 2.seconds, vacancy = 1.seconds, retry = 100.milliseconds, skew = 1.seconds)
    }
}

/** One holder of a [VirtualLeases]; [buckets] is its way to the store and [clock] its own clock. */
class LeaseHolder(
    val id: String,
    val leases: Leases<String, String>,
    val buckets: ScriptedBuckets,
    private val clock: Clock,
) {
    /** Claims [key] now on this holder's clock, keeping the value the key kept before, else [value]. */
    fun claim(
        key: String,
        value: String = "first",
    ) = leases.claim(key, clock.instant()) { previous -> previous ?: value }

    fun release(key: String) = leases.release(key)

    /** The holder stops as a crash would: no further write. */
    fun crash() = leases.close()
}

/** A lease entry as text, `held|holder|claimed|value` or `vacant|value`; anything else reads as no entry. */
object TextLeaseCodec : LeaseCodec<String, String> {
    override fun encode(entry: LeaseEntry<String, String>): ByteArray =
        when (val state = entry.state) {
            is LeaseState.Held -> "held|${state.holder}|${state.claimed}|${entry.value}"
            LeaseState.Vacant -> "vacant|${entry.value}"
        }.encodeToByteArray()

    override fun decode(bytes: ByteArray): LeaseEntry<String, String>? {
        val parts = bytes.decodeToString().split('|')
        return when {
            parts.size == 4 && parts[0] == "held" -> {
                val claimed = runCatching { Instant.parse(parts[2]) }.getOrNull() ?: return null
                LeaseEntry(LeaseState.Held(parts[1], claimed), parts[3])
            }

            parts.size == 2 && parts[0] == "vacant" -> {
                LeaseEntry(LeaseState.Vacant, parts[1])
            }

            else -> {
                null
            }
        }
    }
}
