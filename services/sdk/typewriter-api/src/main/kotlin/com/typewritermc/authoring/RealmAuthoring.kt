package com.typewritermc.authoring

import com.typewritermc.checking.DraftType
import com.typewritermc.identity.PrincipalId
import kotlinx.coroutines.flow.Flow
import skirout.editor.v1.authoring_facts.ExpectationConflict
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The saved authoring of one Realm, read and edited by a program outside it. The Realm decides every edit again when it
 * arrives: what a caller read and planned are only the facts the edit relies on.
 */
interface RealmAuthoring {
    /**
     * Keeps the saved [resources] current while the flow is collected. A state that could not be refreshed in time is
     * sent again as not [fresh][SavedState.fresh], and a fresh one follows once the Realm answers. Only the newest state
     * counts: a slow collector skips the ones in between. Followers of the same resources share the work.
     */
    fun follow(resources: Set<ResourceId>): Flow<SavedState>

    /** The saved [resources] now. Fails with [AuthoringUnavailable] when the Realm is not connected or does not answer. */
    suspend fun read(resources: Set<ResourceId>): EditBaseline

    /**
     * Runs [block] once on the baseline of [reads] and saves everything it wrote as one commit, or nothing. Everything
     * [reads] read counts as what the edit relies on, whenever that was: read what a gesture starts from through them, and
     * an edit someone saved since then refuses this one instead of being overwritten.
     *
     * [initiatedBy] is the person whose act this carries out, and [participants] everyone else who contributed.
     */
    suspend fun <R> edit(
        reads: EditReads,
        initiatedBy: PrincipalId? = null,
        participants: List<PrincipalId> = emptyList(),
        block: suspend context(EditContext) () -> R,
    ): EditOutcome<R>
}

/** Part of the saved state at one moment: what edits made on it rely on. */
interface EditBaseline {
    /** The resources that were asked for and that no saved resource has. */
    val absent: Set<ResourceId>

    /**
     * Starts the reads of one gesture. Only the edit made with them relies on what they read, and only that edit can write
     * the drafts they bound, so gestures on one shared baseline never refuse each other for what the other looked at.
     */
    fun reads(): EditReads
}

/** What one gesture read of [baseline], from the moment it started. Like every reader, it is used by one caller at a time. */
interface EditReads : AuthoredReads {
    val baseline: EditBaseline
}

/** A followed [baseline]. It is [fresh] while the Realm confirmed it recently. */
data class SavedState(
    val baseline: EditBaseline,
    val fresh: Boolean,
)

sealed interface EditOutcome<out R> {
    data class Committed<R>(
        val result: R,
        /** The id of the commit in the Realm's history. */
        val commit: String,
    ) : EditOutcome<R>

    /** The edit was sent and nothing says yet whether it was saved. Settle it through [edit], never by making it again. */
    data class Unknown<R>(
        val edit: PendingEdit<R>,
    ) : EditOutcome<R>

    /** Nothing was saved. */
    data class Refused(
        val message: String,
        /** What is wrong with the edit itself. */
        val problems: List<ValueProblem> = emptyList(),
        /** What was saved since the baseline that the edit relied on, with the value it has now. */
        val conflicts: List<ExpectationConflict> = emptyList(),
    ) : EditOutcome<Nothing>
}

/** An edit whose reply was lost, frozen as it was sent. */
interface PendingEdit<out R> {
    val submission: SubmissionKey

    /** Asks what became of the edit. This never saves anything. */
    suspend fun find(): SubmissionFate

    /** Sends exactly the same edit again. The Realm saves it at most once, however often it arrives. */
    suspend fun resend(): EditOutcome<R>
}

sealed interface SubmissionFate {
    data class Committed(
        val commit: String,
    ) : SubmissionFate

    /** Not saved so far. A message still on its way can save it later. */
    data object NotCommitted : SubmissionFate

    /** The Realm did not answer, or no longer has evidence either way. */
    data object Unknown : SubmissionFate
}

/** The draft of [resource], when it is saved and of this type. */
@OptIn(GeneratedSdkApi::class)
context(reads: AuthoredReads)
fun <D> DraftType<D>.draft(resource: ResourceId): Availability<D> {
    val expected =
        when (val match = match) {
            is ResourceMatch.DefinitionWrapper -> TypeUse.createNamed(definition = match.value, arguments = emptyList())
            is ResourceMatch.TypeWrapper -> TypeUse.NamedWrapper(match.value)
            else -> error("Only a draft of one type can be opened by its resource.")
        }
    return when (val binding = reads.binding(boundPath<Any>(ValueLocation.of(resource), expected))) {
        is Availability.Available -> Availability.Available(bind(binding.value))
        is Availability.Unavailable -> binding
        is Availability.Failed -> binding
    }
}

/** The Realm did not answer a read of its saved authoring. */
class AuthoringUnavailable(
    message: String,
    cause: Throwable? = null,
) : Exception(message, cause)
