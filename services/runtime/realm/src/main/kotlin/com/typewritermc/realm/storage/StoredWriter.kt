package com.typewritermc.realm.storage

import com.typewritermc.stored.Decision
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
    /** One order for overlapping proposals. Each accepted result remains separately durable and visible. */
    suspend fun submitBatch(
        operations: List<StoredOperation>,
        maxChain: Int = 64,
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
            when (val commit = repository.commit(submission, view.result())) {
                is StoredCommit.Decided -> return commit.decision
                StoredCommit.Retry -> yield()
                StoredCommit.OutOfOrder -> delay(1)
            }
        }
    }
}
