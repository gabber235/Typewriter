package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import java.util.UUID

/** Opens a fresh embedded in memory database named after [name], so storage scenarios never share state. */
internal fun Surreal.openTestDatabase(name: String) {
    connect("mem://")
    useNs("typewriter_tests").useDb(name + "_" + UUID.randomUUID().toString().replace("-", ""))
}

/** Each scenario owns an isolated database with the production stored schema. */
internal suspend fun storedDatabase(
    publication: String = "publication",
    keptRefusals: Int = 10,
    body: suspend (StoredRepository) -> Unit,
) {
    Surreal().use { database ->
        database.openTestDatabase("stored")
        database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
        val store = StoredRepository(database, keptRefusals = keptRefusals)
        store.publication(publication)
        body(store)
    }
}
