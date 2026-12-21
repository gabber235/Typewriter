package com.typewritermc.realm.storage

import com.typewritermc.stored.Decision
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.yield
import kotlinx.serialization.json.JsonElement

internal data class StoredOperation(
    val submission: StoredSubmission,
    val owners: Map<String, String>,
    val evaluate: suspend StoredView.() -> Unit,
)

/** Retries fresh evaluations on the realm. No network round trip or database admission encloses a rule call. */
internal class StoredWriter(
    private val repository: StoredRepository,
) {
    private class Retry(
        val operation: StoredOperation,
        val keys: Set<StoredAddress>,
        val age: Long,
        val attempts: Int,
    ) {
        val result = CompletableDeferred<Decision>()
    }

    private val waiting = linkedSetOf<Retry>()
    private var nextAge = 0L

    /** Only collisions enter this queue. The monitor protects selection, never evaluation or database access. */
    private suspend fun retry(request: Retry): Decision {
        synchronized(waiting) { waiting += request }
        try {
            yield()
            val chain = synchronized(waiting) {
                if (request !in waiting) return@synchronized emptyList()
                val keys = request.keys.toMutableSet()
                val candidates = waiting.filter { it.keys.any(keys::contains) || it === request }
                val priority = compareByDescending<Retry> { it.attempts }
                    .thenBy { it.age / MAX_CHAIN }
                    .thenByDescending { candidate -> candidates.count { other -> other.keys.any(candidate.keys::contains) } }
                    .thenBy { it.age }
                val selected = candidates.sortedWith(priority).take(MAX_CHAIN).toMutableList()
                if (request !in selected) selected[selected.lastIndex] = request
                waiting.removeAll(selected.toSet())
                selected
            }
            if (chain.isNotEmpty()) {
                try {
                    val decisions = submitBatch(chain.map { it.operation })
                    chain.zip(decisions).forEach { (entry, decision) -> entry.result.complete(decision) }
                } catch (failure: Throwable) {
                    chain.forEach { it.result.completeExceptionally(failure) }
                    throw failure
                }
            }
            return request.result.await()
        } finally {
            synchronized(waiting) { waiting.remove(request) }
        }
    }

    /** One order for overlapping proposals. Each accepted result remains separately durable and visible. */
    suspend fun submitBatch(
        operations: List<StoredOperation>,
        maxChain: Int = MAX_CHAIN,
    ): List<Decision> {
        require(maxChain > 0)
        val decisions = mutableListOf<Decision>()
        var index = 0
        while (index < operations.size) {
            currentCoroutineContext().ensureActive()
            repository.decision(operations[index].submission)?.let {
                decisions += it
                index++
                continue
            }
            val first = operations[index].submission
            if (repository.prefix(first.engine) + 1 != first.sequence) {
                delay(1)
                continue
            }
            val proposed = linkedMapOf<StoredAddress, JsonElement?>()
            val evaluations = mutableListOf<Pair<StoredOperation, StoredEvaluation>>()
            val publication = checkNotNull(repository.publication()) { "No active stored publication" }
            for (operation in operations.subList(index, minOf(index + maxChain, operations.size))) {
                if (repository.decision(operation.submission) != null) break
                val view = repository.view(publication, operation.owners, proposed)
                try { view.apply { operation.evaluate(this) } } catch (waiting: StoredPending) { break }
                val evaluation = view.result()
                evaluations += operation to evaluation
                proposed.putAll(evaluation.changes)
            }
            if (evaluations.isEmpty()) delay(1)
            for ((operation, evaluation) in evaluations) {
                when (val commit = repository.commit(operation.submission, evaluation)) {
                    is StoredCommit.Decided -> {
                        decisions += commit.decision
                        index++
                    }

                    StoredCommit.Retry -> {
                        break
                    }

                    StoredCommit.OutOfOrder -> {
                        delay(1)
                        break
                    }
                }
            }
            yield()
        }
        return decisions
    }

    suspend fun submit(
        submission: StoredSubmission,
        publication: String,
        owners: Map<String, String>,
        evaluate: suspend StoredView.() -> Unit,
    ): Decision {
        while (true) {
            currentCoroutineContext().ensureActive()
            repository.decision(submission)?.let { return it }
            if (repository.prefix(submission.engine) + 1 != submission.sequence) {
                delay(1)
                continue
            }
            val view = repository.view(repository.publication() ?: publication, owners)
            try { view.evaluate() } catch (waiting: StoredPending) { delay(1); continue }
            val evaluation = view.result()
            when (val commit = repository.commit(submission, evaluation)) {
                is StoredCommit.Decided -> return commit.decision
                StoredCommit.Retry -> {
                    val operation = StoredOperation(submission, owners, evaluate)
                    val age = synchronized(waiting) { nextAge++ }
                    return retry(Retry(operation, evaluation.expected.keys, age, 1))
                }
                StoredCommit.OutOfOrder -> delay(1)
            }
        }
    }
}

private const val MAX_CHAIN = 64
