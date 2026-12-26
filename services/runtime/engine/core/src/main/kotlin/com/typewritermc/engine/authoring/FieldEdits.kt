package com.typewritermc.engine.authoring

import com.typewritermc.authoring.boundPaths
import com.typewritermc.engine.delivery.Exchange
import com.typewritermc.engine.delivery.proves
import com.typewritermc.engine.events.workSubjects
import com.typewritermc.events.Delivered
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.authoringFieldCommit
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import skirout.editor.v1.authoring.AuthoringInvalid
import skirout.editor.v1.authoring.CommitFieldEditRequest
import skirout.editor.v1.authoring.CommitFieldEditResponse
import skirout.editor.v1.authoring.FieldEditAsk
import skirout.editor.v1.event.EventReason
import skirout.editor.v1.event.FieldEditOutcome
import skirout.editor.v1.type_catalog.ValueLocation
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/**
 * Saves the fields servers filled for panel users, as the realm's host [service], over the messaging session the host
 * lends now. The broker lets no other service do this, so it belongs to the panel engine, which proves the users.
 *
 * What is started here runs in [scope] and counts as [work], so a deployment that stops lets a save finish.
 */
class FieldEdits(
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val service: String,
    scope: CoroutineScope,
    private val work: WorkSource,
    private val pause: Duration = 1.seconds,
) {
    /** One save that fails ends alone. */
    private val saves = CoroutineScope(scope.coroutineContext + SupervisorJob(scope.coroutineContext[Job]))

    /** Runs [save], which waits for a server's value about [subject] and submits it. */
    fun <Answer> start(
        subject: Identity,
        save: suspend () -> Answer,
    ): Deferred<Answer> {
        val item = work.begin("fill a field", subject.workSubjects)
        return saves.async { save() }.also { saving -> saving.invokeOnCompletion { item.end() } }
    }

    /**
     * Saves what [engine] gave as [filled] for the field [ask] names, as an edit of [user]. It submits the same request a
     * few times at most until the realm answers. The realm saves at most one value for an ask, so asking again is safe,
     * also for a later run of this engine that got another value. Only a try the realm may have received leaves the result
     * uncertain.
     */
    suspend fun save(
        user: String,
        ask: FieldEditAsk,
        engine: EngineId,
        filled: Delivered.Filled,
    ): FieldEditOutcome {
        val into = ask.event.boundPaths().single()
        if (filled.at != into.location || filled.expected != into.expected) {
            return failed("wrong_field", "The server gave a value for another field.")
        }
        val request = CommitFieldEditRequest(user = user, ask = ask, value = filled.value, engine = WireEngineId(value = engine.value))
        return submit(request, into.location)
    }

    private suspend fun submit(
        request: CommitFieldEditRequest,
        at: ValueLocation,
    ): FieldEditOutcome {
        var received = false
        var unverified = false
        repeat(TRIES) { tried ->
            // The save is counted as work while it waits for another try.
            @Suppress("ForbiddenMethodCall/engineWaits")
            if (tried > 0) delay(pause)
            val session = messaging.value ?: return@repeat
            val scope = RealmServiceRouteScope(session.organizationId, realm, service)
            when (val answer = session.communicator.request(scope.authoringFieldCommit, scope, request, timeout = ANSWER_WITHIN)) {
                is CommunicationResult.Success -> {
                    if (answer.value == CommitFieldEditResponse.UNVERIFIED_ERROR) {
                        unverified = true
                    } else {
                        answer.value.outcome(at, received)?.let { return it }
                        received = true
                    }
                }

                is CommunicationResult.Failure -> {
                    when (answer.error.proves()) {
                        Exchange.NotReceived -> {}

                        is Exchange.Refused -> {
                            if (!received) return failed("value_not_sendable", "The value could not be sent to the realm.")
                        }

                        else -> {
                            received = true
                        }
                    }
                }
            }
        }
        return unanswered(received, unverified)
    }

    private fun unanswered(
        received: Boolean,
        unverified: Boolean,
    ): FieldEditOutcome =
        when {
            received -> FieldEditOutcome.UNCERTAIN
            unverified -> failed("unverified", "The realm could not check whether the user may edit now. Nothing was saved.")
            else -> failed("realm_unavailable", "The realm could not be reached. Nothing was saved.")
        }

    /**
     * What the realm's answer means for the user, or null for one that proves nothing and is worth another try. With
     * [received], an earlier try may have been saved.
     */
    private fun CommitFieldEditResponse.outcome(
        at: ValueLocation,
        received: Boolean,
    ): FieldEditOutcome? =
        when (this) {
            is CommitFieldEditResponse.CommittedWrapper -> {
                FieldEditOutcome.createCommitted(commit = value, at = at)
            }

            is CommitFieldEditResponse.ConflictErrorWrapper -> {
                FieldEditOutcome.ConflictWrapper(value)
            }

            is CommitFieldEditResponse.RejectedErrorWrapper -> {
                FieldEditOutcome.RejectedWrapper(value)
            }

            is CommitFieldEditResponse.CatalogChangedErrorWrapper -> {
                failed("catalog_changed", "The types of the realm changed since the action was sent.")
            }

            is CommitFieldEditResponse.InvalidErrorWrapper -> {
                failed("invalid_edit", value.message)
            }

            is CommitFieldEditResponse.ForbiddenErrorWrapper -> {
                if (received) {
                    FieldEditOutcome.UNCERTAIN
                } else {
                    FieldEditOutcome.DeniedWrapper(EventReason(code = "not_permitted", message = value.message))
                }
            }

            CommitFieldEditResponse.UNKNOWN_SUBMISSION_ERROR -> {
                if (received) FieldEditOutcome.UNCERTAIN else failed("outdated", "The realm changed too much since the action was sent.")
            }

            // An internal failure can follow the durable commit, so it proves nothing.
            else -> {
                null
            }
        }

    private val AuthoringInvalid.message: String get() = diagnostics.joinToString { it.message }

    private fun failed(
        code: String,
        message: String,
    ): FieldEditOutcome = FieldEditOutcome.FailedWrapper(EventReason(code = code, message = message))

    private companion object {
        const val TRIES = 3
        val ANSWER_WITHIN = 5.seconds
    }
}
