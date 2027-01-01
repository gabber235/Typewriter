package com.typewritermc.realm.storage

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.cancellation.CancellationException

/** One kind of background work on what is stored. */
internal enum class StoredStep(
    /** What it does, for the log of a failure. */
    val doing: String,
) {
    Deadlines("starting what is due"),
    Endings("emptying what ended"),
    Changes("handling what changed"),
    Scans("looking for what is not computed yet"),
    Work("running events and computing values"),
}

/** What becomes of a [StoredStep] that failed. Throwing ends the turn. */
internal typealias StoredStepFailed = (step: StoredStep, failure: Exception) -> Unit

/** Runs each of these, also after one that [failed], and tells whether any had something to do. */
@Suppress("TooGenericExceptionCaught")
internal suspend fun Map<StoredStep, suspend () -> Boolean>.runEach(failed: StoredStepFailed): Boolean {
    var progressed = false
    for ((step, run) in this) {
        currentCoroutineContext().ensureActive()
        try {
            progressed = run() || progressed
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            failed(step, failure)
        }
    }
    return progressed
}
