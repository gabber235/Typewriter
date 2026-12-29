package com.typewritermc.engine.stored

import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.IOException
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * A serialized StoredSubmission with engine, epoch and sequence left for the transport to fill. One too large for a message
 * names [kept] by its digest, which the realm's artifact storage must hold before the submission is admitted.
 */
data class EncodedStoredCall(
    val payload: ByteArray,
    val guarded: Boolean,
    val retained: AutoCloseable? = null,
    val kept: ByteArray? = null,
) : AutoCloseable {
    override fun close() {
        retained?.close()
    }
}

interface StoredCallCodec {
    suspend fun encode(write: Write): EncodedStoredCall

    suspend fun encode(write: GuardedWrite): EncodedStoredCall
}

/** Transport failures throw [StoredUnavailable]. Only a definitive realm response returns a decision, with what it [Kept]. */
fun interface StoredCommitTransport {
    suspend fun commit(
        id: SubmissionId,
        payload: ByteArray,
    ): Attempt
}

class StoredUnavailable(
    message: String,
    cause: Throwable? = null,
) : IOException(message, cause)

/**
 * One send owner preserves engine order. Unguarded calls can return Local during an outage. A guarded call stays in
 * its live caller until dispatch. Once dispatch is admitted durably, its uncertain result belongs to this owner.
 * Keep transport, durable admission and the visibility barrier independently injectable.
 */
@Suppress("LongParameterList")
class EngineSubmissions(
    scope: CoroutineScope,
    private val outbox: DurableOutbox,
    private val codec: StoredCallCodec,
    private val transport: StoredCommitTransport,
    private val changed: () -> Unit,
    private val awaitVisible: suspend (SubmissionId) -> Unit,
    private val io: CoroutineDispatcher,
) : Submissions {
    private data class Waiting(
        val call: EncodedStoredCall,
        val caller: Job,
        val result: CompletableDeferred<Attempt>,
    )

    private val wake = Channel<Unit>(Channel.CONFLATED)
    private val guarded = Channel<Waiting>(1)
    private val sending = scope.launch(io) { send() }

    override suspend fun submit(write: Write): Attempt {
        val call = codec.encode(write)
        try {
            if (call.guarded) return awaitGuarded(call)
            val admitted =
                withContext(io) {
                    outbox.admit(call.payload).also {
                        changed()
                        wake.trySend(Unit)
                    }
                }
            awaitVisible(admitted.id)
            return admitted.attempt
        } finally {
            call.close()
        }
    }

    override suspend fun submit(write: GuardedWrite): Decision {
        val call = codec.encode(write)
        return try {
            awaitGuarded(call).await()
        } finally {
            call.close()
        }
    }

    private suspend fun awaitGuarded(call: EncodedStoredCall): Attempt {
        val result = CompletableDeferred<Attempt>()
        val stopped =
            sending.invokeOnCompletion { failure ->
                result.completeExceptionally(IllegalStateException("The engine stopped before the decision was recovered", failure))
            }
        try {
            guarded.send(Waiting(call, currentCoroutineContext().job, result))
            return result.await()
        } finally {
            stopped.dispose()
        }
    }

    private suspend fun send() {
        while (currentCoroutineContext().isActive) {
            val pending = outbox.pending().firstOrNull()
            if (pending != null) {
                val decision = recover(pending)
                outbox.decide(pending.id, decision.await())
                changed()
                continue
            }
            val waiting =
                select<Waiting?> {
                    wake.onReceive { null }
                    guarded.onReceive { it }
                } ?: continue
            if (!waiting.caller.isActive) continue
            val cancellation = waiting.caller.invokeOnCompletion { outbox.reconsider() }
            val admitted =
                try {
                    admitAtDispatch(waiting)
                } catch (_: AdmissionWithdrawn) {
                    continue
                } finally {
                    cancellation.dispose()
                }
            // No suspension separates durable admission from entering the transport. Retrying now recovers an
            // uncertain request even if the original caller is cancelled during the first network suspension.
            changed()
            val submission = outbox.pending().first { it.id == admitted.id }
            val decision = recover(submission)
            outbox.decide(admitted.id, decision.await())
            changed()
            if (decision.await() == com.typewritermc.stored.Committed) awaitVisible(admitted.id)
            waiting.result.complete(decision)
        }
    }

    private suspend fun admitAtDispatch(waiting: Waiting): AdmittedWrite {
        while (true) {
            try {
                return outbox.admit(waiting.call.payload, onlyWhenNoPending = true, stillWanted = { waiting.caller.isActive })
            } catch (_: PendingBeforeDispatch) {
                // An unguarded admission raced this dispatch. Decide it first without assigning the guarded id.
                while (true) {
                    val previous = outbox.pending().firstOrNull() ?: break
                    outbox.decide(previous.id, recover(previous).await())
                    changed()
                }
            }
        }
    }

    private suspend fun recover(submission: QueuedSubmission): Attempt {
        var retry = 1.seconds
        while (true) {
            try {
                // The durable submission already owns its work count throughout every transport retry.
                @Suppress("ForbiddenMethodCall/engineWaits")
                return withTimeout(5.seconds) { transport.commit(submission.id, submission.payload) }
            } catch (cancelled: CancellationException) {
                // A request timeout is uncertain. Engine shutdown still stops this worker immediately.
                if (!currentCoroutineContext().isActive) throw cancelled
                waitAfterFailure(submission.id, cancelled, retry)
            } catch (failure: StoredUnavailable) {
                // No transport failure authorizes a refusal or removal from the durable outbox.
                waitAfterFailure(submission.id, failure, retry)
            }
            retry = (retry * 2).coerceAtMost(5.seconds)
        }
    }

    private suspend fun waitAfterFailure(
        id: SubmissionId,
        failure: Throwable,
        pause: Duration,
    ) {
        Logger.getLogger(EngineSubmissions::class.java.name).log(Level.FINE, "Stored submission $id awaits recovery", failure)
        @Suppress("ForbiddenMethodCall/engineWaits")
        delay(pause)
    }

    /** Stops sending before the lifecycle owner closes the durable file. */
    suspend fun stop() {
        sending.cancelAndJoin()
        guarded.close()
        wake.close()
    }
}
