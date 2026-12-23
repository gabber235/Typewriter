package com.typewritermc.realm.edit

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.realm.authoring.AuthoringSeed
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.kernel.v1.principal_id.PrincipalId

/**
 * Saved authoring kept in memory for tests that need no database. The failure switches stand in for a storage that
 * cannot read, fails before writing, or loses the commit result after writing.
 */
internal class MemoryAuthoringStorage(
    var seed: AuthoringSeed = AuthoringSeed(emptyMap()),
) : AuthoringStorage {
    var failBeforeWrite = false
    var failAfterWrite = false
    var failReads = false

    /** The log and its commits, kept across fixture restarts as the Surreal tables keep them. */
    private var log = AuthoringLog(epoch = "memory", position = 0, retired = 0)
    private val remembered = mutableListOf<Remembered>()

    override fun readCoherent(): AuthoringSeed {
        check(!failReads) { "read unavailable" }
        return seed
    }

    override fun log(): AuthoringLog = log

    override fun receipt(
        caller: PrincipalId,
        key: SubmissionKey,
    ): CommitReceipt? =
        remembered
            .singleOrNull { it.commit.actor.principal == caller && it.key == key }
            ?.let { CommitReceipt(it.commit, it.request) }

    override fun commits(
        after: Long,
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit> =
        remembered
            .map { it.commit }
            .filter { it.position > after && (before == null || it.position < before) }
            .sortedByDescending { it.position }
            .take(limit)

    override fun persistAtomic(
        plan: AuthoringMutationPlan,
        commit: AuthoringCommit,
        attempt: EditAttempt,
        log: AuthoringLog,
    ) {
        check(!failBeforeWrite) { "write unavailable" }
        seed = AuthoringSeed(seed.resources + plan.resources - plan.removedResources)
        remembered += Remembered(commit, attempt.key, attempt.request)
        remembered.removeAll { it.commit.position <= log.retired }
        this.log = log
        check(!failAfterWrite) { "commit result unavailable" }
    }

    private class Remembered(
        val commit: AuthoringCommit,
        val key: SubmissionKey,
        val request: String,
    )
}
