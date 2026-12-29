package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WaitingStart
import com.typewritermc.stored.WaitingStarts
import com.typewritermc.stored.waitingStarts
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import java.time.InstantSource
import java.time.ZoneOffset
import java.util.UUID
import kotlin.time.Instant
import kotlin.time.TestTimeSource
import kotlin.time.asClock
import kotlin.time.toJavaInstant

/** Opens a fresh embedded in memory database named after [name], so storage scenarios never share state. */
internal fun Surreal.openTestDatabase(name: String) {
    connect("mem://")
    useNs("typewriter_tests").useDb(name + "_" + UUID.randomUUID().toString().replace("-", ""))
}

/** A clock whose time passes only when the test adds to this source. */
internal fun TestTimeSource.storedClock(): Clock {
    val moments = asClock(Instant.parse("2026-12-24T18:00:00Z"))
    return InstantSource { moments.now().toJavaInstant() }.withZone(ZoneOffset.UTC)
}

/** Each scenario owns an isolated database with the production stored schema. */
internal suspend fun storedDatabase(
    publication: String? = "publication",
    keptRefusals: Int = 10,
    emptiedAtOnce: Int = 500,
    clock: Clock = Clock.systemUTC(),
    body: suspend (StoredRepository) -> Unit,
) {
    Surreal().use { database ->
        database.openTestDatabase("stored")
        database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
        val store = StoredRepository(database, clock, keptRefusals, emptiedAtOnce)
        if (publication != null) store.publication(publication)
        body(store)
    }
}

/** The links of events of nobody that wait until a server starts them. */
internal fun StoredRepository.waiting(codec: StoredCodec): List<WaitingStart> {
    val row = get(codec.wire(waitingStarts().place).address()) ?: return emptyList()
    return (codec.record(DataValue.serializer.fromJson(row)) as WaitingStarts).starts
}
