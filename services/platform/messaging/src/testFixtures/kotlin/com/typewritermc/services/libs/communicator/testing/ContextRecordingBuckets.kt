package com.typewritermc.services.libs.communicator.testing

import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import kotlinx.coroutines.currentCoroutineContext
import kotlin.coroutines.CoroutineContext
import kotlin.time.Duration

/** One write to a bucket: which [key], and the [element] of the coroutine that wrote it, null for none. */
data class ContextWrite<E : CoroutineContext.Element>(
    val key: String,
    val element: E?,
)

/** [buckets] whose buckets note each create and update with the [element] of the coroutine context that makes it. */
class ContextRecordingBuckets<E : CoroutineContext.Element>(
    private val buckets: KeyValueBuckets,
    private val element: CoroutineContext.Key<E>,
) : KeyValueBuckets {
    private val recorded = mutableListOf<ContextWrite<E>>()

    /** Every create and update so far, in order. */
    val writes: List<ContextWrite<E>> get() = synchronized(recorded) { recorded.toList() }

    override suspend fun open(name: String): KeyValueOpen = buckets.open(name).recording()

    override suspend fun ensure(bucket: KeyValueBucketDeclaration): KeyValueOpen = buckets.ensure(bucket).recording()

    private fun KeyValueOpen.recording(): KeyValueOpen = if (this is KeyValueOpen.Opened) KeyValueOpen.Opened(Recording(bucket)) else this

    private suspend fun record(key: String) {
        val found = currentCoroutineContext()[element]
        synchronized(recorded) { recorded += ContextWrite(key, found) }
    }

    private inner class Recording(
        private val bucket: KeyValueBucket,
    ) : KeyValueBucket by bucket {
        override suspend fun create(
            key: String,
            value: ByteArray,
            ttl: Duration,
        ) = bucket.create(key, value, ttl).also { record(key) }

        override suspend fun update(
            key: String,
            value: ByteArray,
            ttl: Duration,
            revision: Long,
        ) = bucket.update(key, value, ttl, revision).also { record(key) }
    }
}
