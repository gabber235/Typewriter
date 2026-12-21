package com.typewritermc.realm.storage

/** A durable work consumer. Its captured before and after values survive journal acknowledgement and restart. */
internal interface StoredWorkPolicy : AutoCloseable {
    fun accepts(key: String): Boolean

    suspend fun changed(event: StoredInvalidation): List<StoredDependent>

    suspend fun evaluate(work: StoredWork, view: StoredView)

    override fun close() {}
}
