package com.typewritermc.engine.authoring

import com.typewritermc.authoring.AuthoringUnavailable
import com.typewritermc.authoring.SavedState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Follows each set of resources once, however many followers it has. The first follower starts [observe] in [scope], and
 * the last one to leave ends it and forgets what it saw, so a later follower starts from the Realm again.
 */
internal class SharedStates(
    private val scope: CoroutineScope,
    private val observe: suspend (Set<ResourceId>, suspend (SavedState) -> Unit) -> Unit,
) {
    private class Observation {
        val latest = MutableStateFlow<Result<SavedState>?>(null)
        var followers = 0
        lateinit var job: Job
    }

    private val open = HashMap<Set<ResourceId>, Observation>()

    fun follow(resources: Set<ResourceId>): Flow<SavedState> =
        flow {
            val observation = enter(resources)
            try {
                observation.latest.filterNotNull().collect { emit(it.getOrThrow()) }
            } finally {
                leave(resources, observation)
            }
        }

    private fun enter(resources: Set<ResourceId>): Observation =
        synchronized(open) {
            val current = open[resources]?.takeIf { it.job.isActive }
            (current ?: start(resources).also { open[resources] = it }).also { it.followers++ }
        }

    private fun start(resources: Set<ResourceId>): Observation {
        val observation = Observation()
        observation.job =
            scope.launch {
                try {
                    observe(resources) { observation.latest.value = Result.success(it) }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (
                    // Every follower fails with what ended the observation.
                    @Suppress("TooGenericExceptionCaught") failure: Throwable,
                ) {
                    observation.latest.value = Result.failure(failure)
                }
            }
        observation.job.invokeOnCompletion { ended ->
            // Nobody follows when the last one to leave ended it, so whoever still hears this outlived the engine's scope.
            if (ended != null) observation.latest.value = Result.failure(AuthoringUnavailable("The engine is stopping.", ended))
        }
        return observation
    }

    private suspend fun leave(
        resources: Set<ResourceId>,
        observation: Observation,
    ) {
        val last =
            synchronized(open) {
                (--observation.followers == 0).also { last -> if (last && open[resources] === observation) open.remove(resources) }
            }
        if (last) withContext(NonCancellable) { observation.job.cancelAndJoin() }
    }
}
