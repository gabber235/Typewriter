package com.typewritermc.services.libs.communicator.testing

import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueChange
import com.typewritermc.services.libs.communicator.kv.KeyValueEntry
import com.typewritermc.services.libs.communicator.kv.KeyValueKeys
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueRead
import com.typewritermc.services.libs.communicator.kv.KeyValueWatch
import com.typewritermc.services.libs.communicator.kv.KeyValueWrite
import com.typewritermc.services.libs.communicator.kv.keyMatches
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.selects.onTimeout
import kotlinx.coroutines.selects.select
import kotlin.time.Duration

/**
 * Key value buckets in memory, with the semantics of a JetStream key value store that KeyValueBucketContractTest checks
 * against a real broker: one revision sequence per bucket, a time to live per write, and a key that expires once [now]
 * passes its time to live, leaving a marker for its bucket's marker time to live. A bucket is missing until [ensure]
 * created it. Time is whatever [now] says, so a test on virtual time expires keys exactly when it advances past them;
 * a watch waits for the next expiry on its collector's clock, so it is collected on that same virtual time.
 */
class MemoryKeyValueBuckets(
    private val now: () -> Duration,
) : KeyValueBuckets {
    private val buckets = HashMap<String, MemoryBucket>()

    override suspend fun open(name: String): KeyValueOpen =
        synchronized(buckets) { buckets[name] }?.let { KeyValueOpen.Opened(it) } ?: KeyValueOpen.Missing

    override suspend fun ensure(bucket: KeyValueBucketDeclaration): KeyValueOpen =
        KeyValueOpen.Opened(synchronized(buckets) { buckets.getOrPut(bucket.name) { MemoryBucket(bucket.markerTtl) } })

    private inner class MemoryBucket(
        private val markerTtl: Duration,
    ) : KeyValueBucket {
        private val entries = HashMap<String, Stored>()
        private var sequence = 0L
        private val watchers = mutableListOf<Watcher>()

        override suspend fun get(key: String): KeyValueRead =
            synchronized(this) {
                live(key)?.let { KeyValueRead.Found(KeyValueEntry(key, it.value.copyOf(), it.revision)) } ?: KeyValueRead.Absent
            }

        override suspend fun create(
            key: String,
            value: ByteArray,
            ttl: Duration,
        ): KeyValueWrite = synchronized(this) { if (live(key) != null) KeyValueWrite.Conflict else write(key, value, ttl) }

        override suspend fun update(
            key: String,
            value: ByteArray,
            ttl: Duration,
            revision: Long,
        ): KeyValueWrite = synchronized(this) { if (live(key)?.revision != revision) KeyValueWrite.Conflict else write(key, value, ttl) }

        override suspend fun keys(filter: String): KeyValueKeys =
            synchronized(this) { KeyValueKeys.Listed(entries.keys.filter { live(it) != null && keyMatches(filter, it) }.sorted()) }

        override suspend fun watch(filter: String): KeyValueWatch {
            val watcher = Watcher(filter)
            val replay =
                synchronized(this) {
                    watchers += watcher
                    val now = now()
                    entries
                        .filter { (key, stored) -> keyMatches(filter, key) && now < stored.expires + markerTtl }
                        .toList()
                        .sortedBy { (_, stored) -> stored.revision }
                        .map { (key, stored) -> Written(key, stored, now) }
                }
            return KeyValueWatch.Watching(
                flow {
                    try {
                        follow(replay, watcher)
                    } finally {
                        synchronized(this@MemoryBucket) { watchers -= watcher }
                    }
                },
            )
        }

        /** Replays [replay], says the watch caught up, then reports each write [watcher] receives and each expiry when due. */
        @OptIn(ExperimentalCoroutinesApi::class)
        private suspend fun FlowCollector<KeyValueChange>.follow(
            replay: List<Written>,
            watcher: Watcher,
        ) {
            // The keys this watch saw live, with when each expires.
            val live = HashMap<String, Duration>()

            suspend fun expireUntil(instant: Duration) {
                live.entries
                    .filter { it.value <= instant }
                    .sortedBy { it.value }
                    .forEach {
                        live.remove(it.key)
                        emit(KeyValueChange.Expired(it.key))
                    }
            }

            suspend fun put(written: Written) {
                expireUntil(written.at)
                if (written.at < written.stored.expires) {
                    live[written.key] = written.stored.expires
                    emit(KeyValueChange.Put(KeyValueEntry(written.key, written.stored.value.copyOf(), written.stored.revision)))
                } else {
                    emit(KeyValueChange.Expired(written.key))
                }
            }
            replay.forEach { put(it) }
            emit(KeyValueChange.Caught)
            while (true) {
                val next = live.values.minOrNull()
                val written =
                    select {
                        watcher.writes.onReceive { it }
                        if (next != null) onTimeout((next - now()).coerceAtLeast(Duration.ZERO)) { null }
                    }
                if (written == null) expireUntil(now()) else put(written)
            }
        }

        private fun live(key: String): Stored? = entries[key]?.takeIf { now() < it.expires }

        private fun write(
            key: String,
            value: ByteArray,
            ttl: Duration,
        ): KeyValueWrite {
            val revision = ++sequence
            val stored = Stored(value.copyOf(), revision, now() + ttl)
            entries[key] = stored
            watchers.filter { keyMatches(it.filter, key) }.forEach { it.writes.trySend(Written(key, stored, now())) }
            return KeyValueWrite.Written(revision)
        }
    }

    private class Stored(
        val value: ByteArray,
        val revision: Long,
        val expires: Duration,
    )

    /** One write a watch reports: [stored] under [key], written at [at]. */
    private class Written(
        val key: String,
        val stored: Stored,
        val at: Duration,
    )

    /** A running watch of [filter], which receives each later write it matches. */
    private class Watcher(
        val filter: String,
    ) {
        val writes = Channel<Written>(Channel.UNLIMITED)
    }
}
