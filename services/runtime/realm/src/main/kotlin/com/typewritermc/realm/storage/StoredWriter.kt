package com.typewritermc.realm.storage

import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.yield
import kotlinx.serialization.json.JsonElement

internal data class StoredOperation(
    val submission: StoredSubmission,
    val owners: Map<String, String>,
    /** The last change the engine had seen when it made this. */
    val seen: Long = 0,
    val evaluate: suspend StoredView.() -> Unit,
)

/** Only collisions queue. Each caller owns its retry loop even when another caller evaluates its proposal. */
internal class StoredWriter(
    private val repository: StoredRepository,
) {
    private class Retry(
        val operation: StoredOperation,
        val keys: Set<StoredAddress>,
        val age: Long,
        val attempts: Int,
    ) {
        // Null releases this caller to retry after an invalid ancestor, pending input or cancelled worker.
        val result = CompletableDeferred<Attempt?>()
    }

    private val waiting = linkedSetOf<Retry>()
    private var nextAge = 0L

    private fun claim(request: Retry): List<Retry> =
        synchronized(waiting) {
            if (request !in waiting) return@synchronized emptyList()
            val peers =
                waiting
                    .asSequence()
                    .filter { it !== request && it.keys.any(request.keys::contains) }
                    .take(MAX_CHAIN - 1)
                    .toList() + request
            waiting.removeAll(peers.toSet())
            peers
        }

    /** Old requests gain priority at each window. Overlap counts are bounded and computed outside the queue lock. */
    private fun ordered(peers: List<Retry>): List<Retry> {
        val blocked = peers.associateWith { candidate -> peers.count { other -> other.keys.any(candidate.keys::contains) } }
        return peers.sortedWith(
            compareBy<Retry> { it.age / MAX_CHAIN - it.attempts }
                .thenByDescending { blocked.getValue(it) }
                .thenBy { it.age },
        )
    }

    private suspend fun retry(request: Retry): Attempt? {
        synchronized(waiting) { waiting += request }
        try {
            yield()
            val peers = claim(request)
            try {
                if (peers.isNotEmpty()) runChain(ordered(peers))
            } finally {
                peers.forEach { it.result.complete(null) }
            }
            return request.result.await()
        } finally {
            synchronized(waiting) { waiting.remove(request) }
        }
    }

    // Each extension failure belongs to its own submission, even when another caller runs the chain.
    @Suppress("TooGenericExceptionCaught")
    private suspend fun proposal(
        request: Retry,
        publication: String?,
        proposed: Map<StoredAddress, JsonElement?>,
    ): StoredEvaluation? {
        val operation = request.operation
        repository.decision(operation.submission)?.let {
            request.result.complete(it)
            return null
        }
        val view = repository.view(publication, operation.owners, proposed, operation.seen)
        try {
            operation.evaluate(view)
            return view.result().takeIf { it.pending.isEmpty() }
        } catch (_: StoredPending) {
            return null
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            request.result.completeExceptionally(failure)
            return null
        }
    }

    /** Evaluate over preceding proposals. A conflict or a different decision invalidates every remaining proposal. */
    private suspend fun runChain(chain: List<Retry>) {
        val publication = repository.publication()
        val proposed = linkedMapOf<StoredAddress, JsonElement?>()
        val evaluations = mutableListOf<Pair<Retry, StoredEvaluation>>()
        for (request in chain) {
            val evaluation = proposal(request, publication, proposed) ?: break
            evaluations += request to evaluation
            // What rows read as after something ended is known once that is stored.
            if (evaluation.ended.isNotEmpty()) break
            proposed.putAll(evaluation.changes)
        }
        for ((request, evaluation) in evaluations) {
            currentCoroutineContext().ensureActive()
            val commit = repository.commit(request.operation.submission, evaluation) as? StoredCommit.Decided ?: break
            request.result.complete(commit.decision)
            if (commit.decision != evaluation.decision) break
        }
    }

    suspend fun submitBatch(
        operations: List<StoredOperation>,
        maxChain: Int = MAX_CHAIN,
    ): List<Attempt> {
        require(maxChain in 1..MAX_CHAIN)
        val decisions = mutableListOf<Attempt>()
        while (decisions.size < operations.size) {
            val first = decisions.size
            val chain =
                operations.subList(first, minOf(first + maxChain, operations.size)).map {
                    Retry(it, emptySet(), 0, 0)
                }
            runChain(chain)
            for (request in chain) {
                if (!request.result.isCompleted) break
                decisions += checkNotNull(request.result.await())
            }
            if (first == decisions.size) delay(1) else yield()
        }
        return decisions
    }

    suspend fun submit(
        submission: StoredSubmission,
        publication: String?,
        owners: Map<String, String>,
        seen: Long = 0,
        evaluate: suspend StoredView.() -> Unit,
    ): Attempt {
        val operation = StoredOperation(submission, owners, seen, evaluate)
        val age = synchronized(waiting) { nextAge++ }
        var attempts = 0
        while (true) {
            currentCoroutineContext().ensureActive()
            repository.decision(submission)?.let { return it }
            if (repository.prefix(submission.engine) + 1 != submission.sequence) {
                delay(1)
                continue
            }
            val view = repository.view(repository.publication() ?: publication, owners, seen = seen)
            try {
                view.evaluate()
            } catch (_: StoredPending) {
                delay(1)
                continue
            }
            val evaluation = view.result()
            when (val commit = repository.commit(submission, evaluation)) {
                is StoredCommit.Decided -> return commit.decision
                StoredCommit.Retry -> retry(Retry(operation, evaluation.expected.keys, age, ++attempts))?.let { return it }
                StoredCommit.OutOfOrder -> delay(1)
            }
        }
    }
}

private const val MAX_CHAIN = 64
