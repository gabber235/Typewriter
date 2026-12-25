package com.typewritermc.realm.storage

import com.typewritermc.events.BoundRuleInputs
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.logging.Level
import java.util.logging.Logger

/** Bridges replayable provider snapshots into the same durable invalidation and validation used by rows. */
internal class StoredProviderStates(
    private val repository: StoredRepository,
    providers: List<RuleProvider>,
) : AutoCloseable {
    private val owner = SupervisorJob()
    private val scope = CoroutineScope(owner + Dispatchers.IO)
    private val sources = providers.mapNotNull { provider -> provider.state?.let { Source(provider.id, it) } }.associateBy { it.id }

    init {
        require(providers.map { it.id }.distinct().size == providers.size) { "Rule provider ids must be unique" }
        // Until initial replay is stored, a previous runtime's snapshot cannot establish readiness.
        sources.values.forEach { repository.providerState(it.id, RuleAnswer.Pending) }
        sources.values.forEach { source -> scope.launch { watch(source) } }
    }

    suspend fun capture(
        view: StoredView,
        snapshots: Map<String, RuleAnswer<String>>,
    ) {
        check(owner.isActive) { "Stored provider watches are closed" }
        for ((id, snapshot) in snapshots) {
            val source = checkNotNull(sources[id]) { "Provider state changed during its lifetime: $id" }
            source.lock.withLock {
                check(owner.isActive) { "Stored provider watches are closed" }
                repository.providerState(id, if (source.active) source.state.value else RuleAnswer.Pending)
                view.provider(id, snapshot)
            }
        }
    }

    // The provider and native database are external boundaries; isolate their failures while preserving owner cancellation.
    @Suppress("TooGenericExceptionCaught")
    private suspend fun watch(source: Source) {
        var retry = 100L
        while (scope.isActive) {
            try {
                source.state.collect {
                    source.lock.withLock {
                        // Read under the same lock as dispatch. An older queued emission cannot regress the token.
                        repository.providerState(source.id, source.state.value)
                        source.active = true
                        retry = 100L
                    }
                }
            } catch (failure: Exception) {
                currentCoroutineContext().ensureActive()
                source.lock.withLock {
                    source.active = false
                    runCatching { repository.providerState(source.id, RuleAnswer.Pending) }.exceptionOrNull()?.let(failure::addSuppressed)
                }
                log.log(Level.WARNING, "Stored provider ${source.id} could not publish its availability", failure)
                delay(retry)
                retry = (retry * 2).coerceAtMost(5_000L)
            }
        }
    }

    override fun close() {
        runBlocking { owner.cancelAndJoin() }
    }

    private class Source(
        val id: String,
        val state: StateFlow<RuleAnswer<String>>,
    ) {
        val lock = Mutex()
        var active = false
    }

    private companion object {
        val log: Logger = Logger.getLogger(StoredProviderStates::class.java.name)
    }
}

/**
 * A durable worker never treats a disconnected or raced resolution as actual absence. An input that is really absent
 * while it is required is given to [missing].
 */
internal suspend fun BoundRuleInputs.resolveStored(
    values: Map<String, Any?>,
    view: StoredView,
    providers: StoredProviderStates,
    missing: (RuleInput) -> Unit = {},
): List<Any?>? {
    val resolved = resolveTracked(values)
    providers.capture(view, resolved.providers)
    resolved.missing?.let(missing)
    return when (val answer = resolved.answer) {
        RuleAnswer.Pending -> throw StoredPending(emptySet())
        is RuleAnswer.Ready -> answer.value
    }
}
