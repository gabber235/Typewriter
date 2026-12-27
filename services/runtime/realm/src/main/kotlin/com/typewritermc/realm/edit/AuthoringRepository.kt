package com.typewritermc.realm.edit

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.authoring.edit.digest
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.types.requireValid
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringActor
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.AuthoringDiagnostic
import skirout.editor.v1.authoring.AuthoringInvalid
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitFieldEditRequest
import skirout.editor.v1.authoring.CommitFieldEditResponse
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.FieldFill
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.principal_id.PrincipalId
import skirout.kernel.v1.resource_id.ResourceId
import com.typewritermc.identity.PrincipalId as PrincipalKinds

/**
 * Accepts edits when their original expected facts still hold, and remembers what each commit changed. A committed
 * attempt is never applied again, and an attempt whose admission can no longer be proved is never applied at all.
 */
interface AuthoringRepository {
    /** What a submission made on the state saved now carries. */
    val window: AdmissionWindow

    suspend fun commit(
        edit: PreparedEdit,
        attempt: EditAttempt,
    ): CommitPreparedEditResponse

    /**
     * Saves the value [request] gives for the one field its event names, as the user [attempt] was made for, when
     * [standing] allows it. The edit is made here, so the caller decides no other part of it. An ask that was saved before
     * answers with that commit, whatever its value and its standing are now.
     */
    suspend fun commitField(
        request: CommitFieldEditRequest,
        attempt: EditAttempt,
        standing: FieldEditStanding,
    ): CommitFieldEditResponse

    /** Reverses [commit] as a new commit, or says what stands in the way. */
    suspend fun undo(
        commit: AuthoringCommitId,
        attempt: EditAttempt,
    ): UndoAuthoringCommitResponse

    /**
     * What became of the submission [caller] named [key] on [window], sent in the request with the digest [request]. It
     * only reads and can never admit anything.
     */
    suspend fun submission(
        caller: PrincipalId,
        key: SubmissionKey,
        window: AdmissionWindow,
        request: String,
    ): QueryAuthoringSubmissionResponse

    /** At most [limit] commits, newest first, from those before the position [before] when there is one. */
    suspend fun history(
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit>
}

/** One save attempt of a verified caller. [request] is the digest of what the caller asked, so a resend proves itself. */
class EditAttempt private constructor(
    val actor: AuthoringActor,
    val key: SubmissionKey,
    val window: AdmissionWindow,
    val reply: AuthoringScope,
    val request: String,
) {
    companion object {
        /**
         * The attempt [caller] sent as [submission] in the request with the digest [request]. Only the transport may name
         * the caller. Throws [IllegalArgumentException] for a key no client may send, and for a person the submission
         * names without a kind or an id. Kinds are open, so any other one is kept as it was sent.
         */
        fun of(
            caller: PrincipalId,
            submission: EditSubmission,
            request: String,
        ): EditAttempt {
            (listOfNotNull(submission.initiatedBy) + submission.participants).forEach { person ->
                require(person.kind.isNotBlank() && person.id.isNotBlank()) { "Everyone a submission names needs a kind and an id." }
            }
            return EditAttempt(
                actor =
                    AuthoringActor(
                        principal = caller,
                        initiatedBy = submission.initiatedBy,
                        participants = submission.participants,
                        filled = null,
                    ),
                key = SubmissionKey(submission.key),
                window = submission.window,
                reply = submission.reply,
                request = request,
            )
        }

        /**
         * The attempt of the user [fill] names, whom [service] proved. Only the transport may name the service, and only
         * the realm's host may be it. The attempt is named by what the user asked and not by the value, so an ask that is
         * sent again with another value is a resend. Throws [IllegalArgumentException] for a blank user or engine, for an
         * event without a type, and for a key no client may send.
         */
        fun filling(
            service: PrincipalId,
            fill: CommitFieldEditRequest,
        ): EditAttempt {
            require(fill.user.isNotBlank()) { "A filled field needs the user it is filled for." }
            require(fill.engine.value.isNotBlank()) { "A filled field needs the engine that gave its value." }
            val event = requireNotNull(fill.ask.event as? DataValue.NamedWrapper) { "A filled field needs the event that asked for it." }
            return EditAttempt(
                actor =
                    AuthoringActor(
                        principal = PrincipalId(kind = PrincipalKinds.USER, id = fill.user),
                        initiatedBy = null,
                        participants = emptyList(),
                        filled =
                            FieldFill(
                                service = service,
                                engine = fill.engine,
                                event =
                                    event.value.actualType.definition
                                        .requireValid(),
                            ),
                    ),
                key = SubmissionKey(fill.ask.key),
                window = fill.ask.basis.window,
                reply = AuthoringScope.ResourcesWrapper(emptyList()),
                request = fill.ask.digest(),
            )
        }
    }
}

/**
 * Where the realm's log of commits stands. Every commit after [retired] up to [position] has its receipt and history;
 * those up to [retired] are forgotten for good.
 */
internal data class AuthoringLog(
    val epoch: String,
    val position: Long,
    val retired: Long,
) {
    val window: AdmissionWindow get() = AdmissionWindow(epoch = epoch, position = position)

    /**
     * Whether a submission of [window] without a receipt was certainly never admitted. It could only have been admitted
     * after the window's position, and every commit since is still remembered.
     */
    fun proves(window: AdmissionWindow): Boolean = window.epoch == epoch && window.position in retired..position

    /** The log after one more commit, forgetting all but the newest [kept]. */
    fun next(kept: Int): AuthoringLog = copy(position = position + 1, retired = maxOf(retired, position + 1 - kept))
}

/** The commit an attempt made, with the digest of the request that made it. */
internal data class CommitReceipt(
    val commit: AuthoringCommit,
    val request: String,
)

internal interface AuthoringStorage {
    fun readCoherent(): AuthoringSeed

    /** The log as stored, starting one when this storage has none. */
    fun log(): AuthoringLog

    /** The receipt of the attempt [caller] named [key], or null when no remembered commit has it. */
    fun receipt(
        caller: PrincipalId,
        key: SubmissionKey,
    ): CommitReceipt?

    /** The remembered commits after position [after] and before [before], newest first, at most [limit]. */
    fun commits(
        after: Long,
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit>

    /**
     * Saves [plan], its [commit] with the receipt of [attempt], and [log], the log with this commit in it, in one
     * transaction, which also forgets the commits [log] retires.
     */
    fun persistAtomic(
        plan: AuthoringMutationPlan,
        commit: AuthoringCommit,
        attempt: EditAttempt,
        log: AuthoringLog,
    )
}

/** The refusal of a commit request no editor may send, naming [code] and the [message] that explains it. */
internal fun invalidRequest(
    code: String,
    message: String,
) = AuthoringInvalid(diagnostics = listOf(AuthoringDiagnostic(code = code, message = message, resource = null, path = null)))
