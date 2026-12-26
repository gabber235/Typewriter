package com.typewritermc.realm.session

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.realm.storage.Retries
import com.typewritermc.realm.storage.StoredRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map

/**
 * Admits the engines the topology attaches to the realm, on whichever host, so an engine can store something before its
 * first player. An engine that left the topology ends with everything stored for it. Being offline ends nothing.
 */
internal class EngineAdmissions(
    private val repository: StoredRepository,
    private val retries: Retries,
    private val encode: (Identity) -> String,
) {
    /**
     * Keeps the admitted engines those of [attached]. While it is unknown, every engine stays as it was. Engines that
     * could not be admitted are tried again, until they are or others are attached.
     */
    suspend fun follow(attached: Flow<Map<String, String>?>) =
        attached
            .filterNotNull()
            .map { it.keys }
            .distinctUntilChanged()
            .collectLatest { engines -> retries.until("realm.engines.admit", "realm-engines-admit-failed") { admit(engines) } }

    private fun admit(engines: Set<String>) = repository.admitEngines(engines.mapTo(linkedSetOf()) { encode(Engine(EngineId(it))) })
}

/**
 * Which service may speak for which engine. The broker proves the service of a request, and the topology, [attached],
 * says which engines that service runs. While the topology is unknown nothing is decided, so the sender tries again.
 */
internal class EngineOwners(
    private val attached: () -> Map<String, String>?,
    private val encode: (Identity) -> String,
) {
    private val known get() = checkNotNull(attached()) { "The engines of this realm are not known yet" }

    /**
     * The engine that [service] sends as when it names itself [engine]. A name the topology does not know is no engine,
     * so it can write ordinary data but report for nobody. The name of another service's engine is refused.
     */
    fun sender(
        service: String,
        engine: String,
    ): Sender =
        when (known[engine]) {
            null -> Sender.Unlisted
            service -> Sender.Listed(Engine(EngineId(engine)))
            else -> Sender.Impostor
        }

    /** Whether [owner] is the engine of a service other than [service]. */
    fun foreign(
        service: String,
        owner: String,
    ): Boolean = known.any { (engine, runs) -> runs != service && encode(Engine(EngineId(engine))) == owner }
}

/** Who sent a stored request. */
internal sealed interface Sender {
    data class Listed(
        val engine: Engine,
    ) : Sender

    data object Unlisted : Sender

    data object Impostor : Sender
}
