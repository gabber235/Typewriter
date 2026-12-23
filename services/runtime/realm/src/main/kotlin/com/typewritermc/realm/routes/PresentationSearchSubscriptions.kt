package com.typewritermc.realm.routes

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.yield
import skirout.editor.v1.search.RealmPresentationSearchStatus
import skirout.editor.v1.search.RealmPresentationSearchUpdate
import java.util.concurrent.ConcurrentHashMap
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * Names one running search: the [user] the broker let ask for it, and the [search] token its panel made for it.
 *
 * The user comes from the request's address and never from its payload, so a member reaches only its own searches.
 */
data class PresentationSearchId(
    val user: String,
    val search: String,
)

/**
 * Owns the running presentation searches, at most one per [PresentationSearchId].
 *
 * One coroutine in [scope] is the whole life of a search, from before it captures anything until after its last update.
 * It always runs far enough to release what it captured, so a search holds its leases with `use` and needs no cleanup
 * for being replaced, cancelled or outliving its scope. A panel that disappears cancels nothing, so a search also ends
 * after [SEARCH_STALL_LIMIT] without progress. The reason it failed is sent once the search let go of everything, so a
 * transport that accepts nothing keeps no lease.
 */
internal class PresentationSearchSubscriptions(
    private val scope: CoroutineScope,
) {
    private val jobs = ConcurrentHashMap<PresentationSearchId, Job>()

    /**
     * Runs [search] as the only search of [id] and returns its answer to the request.
     *
     * The previous search is retired before [search] captures anything, so of two overlapping requests the later one
     * stays. A failure before the answer is thrown here, and one after it fails the search's coroutine.
     */
    suspend fun open(
        id: PresentationSearchId,
        subscriptionId: String,
        updates: RealmPresentationSearchUpdatePublisher,
        search: suspend PresentationSearchSubscription.() -> Unit,
    ): RealmPresentationSearchUpdate {
        val answer = CompletableDeferred<RealmPresentationSearchUpdate>()
        // Undispatched, because a coroutine that waits for a dispatch never runs when it is cancelled first.
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val job = currentCoroutineContext().job
            jobs.put(id, job)?.cancel()
            try {
                runCatching {
                    val subscription = PresentationSearchSubscription(subscriptionId, answer, updates)
                    subscription.search()
                    check(answer.isCompleted) { "A presentation search ended without answering its request." }
                    subscription.reportFailure()
                }.onFailure { failure -> if (!answer.completeExceptionally(failure)) throw failure }
            } finally {
                jobs.remove(id, job)
            }
        }
        return answer.await()
    }

    /** Retires the search of [id], also while it is still being prepared. False when there is none. */
    fun cancel(id: PresentationSearchId): Boolean {
        val job = jobs.remove(id) ?: return false
        job.cancel()
        return true
    }
}

/** What one search says to the panel: one answer to its request, then updates until it is retired. */
internal class PresentationSearchSubscription(
    private val subscriptionId: String,
    private val answer: CompletableDeferred<RealmPresentationSearchUpdate>,
    private val updates: RealmPresentationSearchUpdatePublisher,
) {
    /** How many updates reached the transport. Each one starts the wait for the next again. */
    private val progress = MutableStateFlow(0)

    /** Why the search failed, until [reportFailure] sends it. */
    private var failed: RealmPresentationSearchUpdate? = null

    /** Answers the request with [reason] instead of a search. The search has nothing left to do. */
    fun refuse(reason: RealmPresentationSearchUpdate) = answerOnce(reason)

    /** Answers that the search is loading and continues apart from the request, unless it was retired meanwhile. */
    suspend fun accept() {
        answerOnce(searchSnapshot(subscriptionId, RealmPresentationSearchStatus.LOADING, emptyList()))
        yield()
    }

    /**
     * Ends the search with the update [search] returns, or keeps the reason it failed for [reportFailure].
     *
     * A cancellation the search ran into by itself, such as a timeout of its own, is a failure like any other: whoever
     * asked still waits for an ending. Only a retired search ends without one. A search that publishes nothing for
     * [SEARCH_STALL_LIMIT] is stopped and fails, which needs it to cooperate with cancellation.
     */
    suspend fun conclude(
        fallback: String,
        search: suspend () -> RealmPresentationSearchUpdate,
    ) {
        runCatching { whileProgressing { publish(search()) } }
            .onFailure { failure -> failed = searchFailure(subscriptionId, failure, fallback) }
    }

    /**
     * Sends the reason a concluded search failed, if it did and was not retired. A reason too large for a message is
     * replaced by a short one, so the panel still learns that the search ended and whether its rows were denied. A
     * transport that accepts nothing within [FAILURE_DELIVERY_LIMIT] is given up on, and the panel notices the silence
     * itself.
     */
    suspend fun reportFailure() {
        val reason = failed ?: return
        withTimeoutOrNull(FAILURE_DELIVERY_LIMIT) {
            try {
                publish(reason)
            } catch (_: SearchUpdateTooLarge) {
                publish(shortReason(denied = reason is RealmPresentationSearchUpdate.PermissionDeniedErrorWrapper))
            }
        }
    }

    /**
     * Publishes [update], or ends the search when it was retired.
     *
     * Only the transport knows what fits one message. An update it has no room for goes out in two halves, which are
     * halved again as needed, so a value is encoded once more for every halving and not for every other part. One that
     * cannot be divided fails the search, after the parts before it were sent.
     */
    suspend fun publish(update: RealmPresentationSearchUpdate) {
        currentCoroutineContext().ensureActive()
        try {
            updates.publish(update)
        } catch (tooLarge: SearchUpdateTooLarge) {
            val (first, rest) = update.halves() ?: throw SearchUpdateTooLarge(update.tooLargeReason, tooLarge)
            publish(first)
            return publish(rest)
        }
        progress.update { it + 1 }
    }

    private fun shortReason(denied: Boolean): RealmPresentationSearchUpdate {
        if (!denied) {
            return unavailableRealmPresentationSearchUpdate(subscriptionId, "The search failed for a reason that is too large to send")
        }
        return RealmPresentationSearchUpdate.createPermissionDeniedError(
            subscriptionId = subscriptionId,
            diagnostics = listOf(realmDiagnostic("Permission was denied for a reason that is too large to send")),
        )
    }

    private suspend fun whileProgressing(work: suspend () -> Unit) =
        coroutineScope {
            val stall =
                launch {
                    progress.collectLatest {
                        delay(SEARCH_STALL_LIMIT)
                        throw SearchStalled()
                    }
                }
            work()
            stall.cancel()
        }

    private fun answerOnce(update: RealmPresentationSearchUpdate) =
        check(answer.complete(update)) { "A presentation search answers its request once." }
}

/** Thrown by a publisher that has no room for an update in one message. It sent nothing of it, so it may be divided. */
internal class SearchUpdateTooLarge(
    message: String = "A search update is too large to send",
    cause: Throwable? = null,
) : Exception(message, cause)

/** How long a running search may publish nothing before it is stopped. The panel waits a little longer for its steps. */
internal val SEARCH_STALL_LIMIT: Duration = 2.minutes

/** How long a search that already ended may try to say why. */
internal val FAILURE_DELIVERY_LIMIT: Duration = 10.seconds

private class SearchStalled : Exception("The search was stopped because nothing new arrived for $STALL_MINUTES minutes")

private val STALL_MINUTES = SEARCH_STALL_LIMIT.inWholeMinutes

/**
 * This update as two that say the same one after the other, or null when it holds only one thing.
 *
 * The first carries values alone. What the update says as a whole, its status, guidance and diagnostics, stays with the
 * second, so a search never ends before all its values were sent and large guidance is not repeated with every part.
 */
private fun RealmPresentationSearchUpdate.halves(): Pair<RealmPresentationSearchUpdate, RealmPresentationSearchUpdate>? {
    if (this !is RealmPresentationSearchUpdate.SnapshotWrapper) return null
    val saysMore = value.guidance.isNotEmpty() || value.diagnostics.isNotEmpty()
    val cut =
        when (value.values.size) {
            0 -> return null
            1 -> if (saysMore) 1 else return null
            else -> value.values.size / 2
        }
    return searchSnapshot(value.subscriptionId, RealmPresentationSearchStatus.LOADING, value.values.take(cut)) to
        RealmPresentationSearchUpdate.SnapshotWrapper(value.copy(values = value.values.drop(cut)))
}

/** Why the search fails when this update cannot be divided and still has no room. */
private val RealmPresentationSearchUpdate.tooLargeReason: String
    get() {
        val snapshot = (this as? RealmPresentationSearchUpdate.SnapshotWrapper)?.value
        return when {
            snapshot == null -> "A search update is too large to send"
            snapshot.values.isNotEmpty() -> "A search result is too large to send"
            else -> "The guidance of a search is too large to send"
        }
    }
