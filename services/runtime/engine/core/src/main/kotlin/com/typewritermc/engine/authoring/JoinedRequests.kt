package com.typewritermc.engine.authoring

import com.typewritermc.authoring.AuthoringUnavailable
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/**
 * Lets callers that ask for the same thing at the same time share one request. Nothing is kept once it is answered: a
 * later caller asks again. The request runs in [scope] and is cancelled when the last caller waiting for it leaves.
 */
internal class JoinedRequests<K : Any, V>(
    private val scope: CoroutineScope,
) {
    private class Request<V>(
        val answer: Deferred<Result<V>>,
    ) {
        var waiting = 0
    }

    private val open = HashMap<K, Request<V>>()

    /** The answer of the open request for [key], or of [ask] when there is none. */
    suspend fun join(
        key: K,
        ask: suspend () -> V,
    ): V {
        val request =
            synchronized(open) {
                val current = open[key]?.takeUnless { it.answer.isCompleted }
                (current ?: Request(scope.async(start = CoroutineStart.LAZY) { runCatching { ask() } }).also { open[key] = it })
                    .also { it.waiting++ }
            }
        try {
            return request.answer.await().getOrThrow()
        } catch (cancelled: CancellationException) {
            currentCoroutineContext().ensureActive()
            // This caller goes on, so it was the shared request that ended.
            throw AuthoringUnavailable("The engine is stopping.", cancelled)
        } finally {
            val last =
                synchronized(open) {
                    (--request.waiting == 0).also { last -> if (last && open[key] === request) open.remove(key) }
                }
            if (last) request.answer.cancel()
        }
    }

    /** Makes the next caller ask again, because an open request may answer with what was true before. */
    fun outdate() = synchronized(open) { open.clear() }
}
