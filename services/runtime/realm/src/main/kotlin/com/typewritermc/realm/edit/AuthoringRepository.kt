package com.typewritermc.realm.edit

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.services.libs.utils.sha256Hex
import okio.ByteString
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringActor
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.AuthoringDiagnostic
import skirout.editor.v1.authoring.AuthoringInvalid
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.principal_id.PrincipalId
import skirout.kernel.v1.resource_id.ResourceId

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

    /** Reverses [commit] as a new commit, or says what stands in the way. */
    suspend fun undo(
        commit: AuthoringCommitId,
        attempt: EditAttempt,
    ): UndoAuthoringCommitResponse

    /** What became of the submission [caller] named [key] on [window]. It only reads and can never admit anything. */
    suspend fun submission(
        caller: PrincipalId,
        key: SubmissionKey,
        window: AdmissionWindow,
    ): QueryAuthoringSubmissionResponse

    /** At most [limit] commits, newest first, from those before the position [before] when there is one. */
    suspend fun history(
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit>
}

/** One save attempt of a verified caller. [request] is the digest of the whole request, so a resend proves itself. */
class EditAttempt private constructor(
    val actor: AuthoringActor,
    val key: SubmissionKey,
    val window: AdmissionWindow,
    val reply: AuthoringScope,
    val request: String,
) {
    companion object {
        /**
         * The attempt [caller] sent as [submission] in the request [bytes]. Only the transport may name the caller.
         * Throws [IllegalArgumentException] for a key no client may send.
         */
        fun of(
            caller: PrincipalId,
            submission: EditSubmission,
            bytes: ByteString,
        ): EditAttempt =
            EditAttempt(
                actor =
                    AuthoringActor(
                        principal = caller,
                        initiatedBy = submission.initiatedBy,
                        participants = submission.participants,
                    ),
                key = SubmissionKey(submission.key),
                window = submission.window,
                reply = submission.reply,
                request = bytes.toByteArray().sha256Hex(),
            )
    }
}

data class AuthoringMutationPlan(
    val resources: Map<ResourceId, AuthoringRecord>,
    val removedResources: Set<ResourceId>,
    val relations: RelationProjectionDelta,
    /** The links each deletion read to decide what it cascades to or is restricted by; the edit relies on them. */
    val deletionReads: Set<LinksRead>,
)

/** A read of the links of [relation] at [resource] in [direction]. */
data class LinksRead(
    val resource: ResourceId,
    val relation: RelationId,
    val direction: TraversalDirection,
)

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
