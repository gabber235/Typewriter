package com.typewritermc.realm.storage

/** A durable work consumer. Its captured before and after values survive journal acknowledgement and restart. */
internal interface StoredWorkPolicy : AutoCloseable {
    fun accepts(key: String): Boolean

    val outputs: Set<String> get() = emptySet()

    /** Whose deadlines this policy runs in [publication]. Those of anyone else wait until whoever runs them is back. */
    suspend fun deadlines(publication: String): Set<String> = emptySet()

    fun scanKeys(publication: String): Map<String, Set<String>> = emptyMap()

    suspend fun enumerate(
        scan: StoredScan,
        limit: Int,
    ): StoredSeedPage? = null

    suspend fun changed(event: StoredInvalidation): List<StoredDependent>

    suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    )

    override fun close() {}
}
