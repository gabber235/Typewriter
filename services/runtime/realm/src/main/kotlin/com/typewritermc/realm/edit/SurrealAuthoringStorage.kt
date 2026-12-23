package com.typewritermc.realm.edit

import com.surrealdb.RecordId
import com.surrealdb.Surreal
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.realm.storage.encodeSkir
import com.typewritermc.realm.storage.inTransaction
import com.typewritermc.realm.storage.surrealRecordId
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.principal_id.PrincipalId
import java.util.UUID

/**
 * Commits a Realm remembers, each with its receipt and what it changed. It bounds how far back an undo reaches and how
 * old an unanswered save may be before its result is unknown.
 */
internal const val COMMITS_KEPT = 1024

private val LOG = RecordId("authoring_log", "current")

/** Writes authored objects, declared links, derived text and the commit with its receipt in one database transaction. */
internal class SurrealAuthoringStorage(
    private val database: Surreal,
    private val relationStore: DeclaredRelationStore = SurrealDeclaredRelationStore(),
) : AuthoringStorage {
    override fun readCoherent() = SurrealAuthoringSeedLoader(database).load()

    override fun log(): AuthoringLog =
        database.inTransaction { transaction ->
            val stored = transaction.query("SELECT epoch, position, retired FROM ONLY \$log;", mapOf("log" to LOG)).take(0)
            if (stored.isNone || stored.isNull) {
                AuthoringLog(epoch = UUID.randomUUID().toString(), position = 0, retired = 0).also { log ->
                    transaction
                        .query(
                            "CREATE ONLY \$log SET epoch = \$epoch, position = 0, retired = 0;",
                            mapOf(
                                "log" to LOG,
                                "epoch" to log.epoch,
                            ),
                        ).take(0)
                }
            } else {
                val row = stored.getObject()
                AuthoringLog(row.get("epoch").getString(), row.get("position").getLong(), row.get("retired").getLong())
            }
        }

    override fun receipt(
        caller: PrincipalId,
        key: SubmissionKey,
    ): CommitReceipt? =
        database
            .query(
                "SELECT request, content FROM authoring_commit WHERE caller_kind = \$kind AND caller_id = \$id AND submission = \$key;",
                mapOf("kind" to caller.kind, "id" to caller.id, "key" to key.value),
            ).take(0)
            .getArray()
            .map { it.getObject() }
            .singleOrNull()
            ?.let { CommitReceipt(decode(it.get("content").getString()), it.get("request").getString()) }

    override fun commits(
        after: Long,
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit> =
        database
            .query(
                "SELECT position, content FROM authoring_commit WHERE position > \$after AND position < \$before ORDER BY position DESC LIMIT \$limit;",
                mapOf("after" to after, "before" to (before ?: Long.MAX_VALUE), "limit" to limit),
            ).take(0)
            .getArray()
            .map { decode(it.getObject().get("content").getString()) }

    override fun persistAtomic(
        plan: AuthoringMutationPlan,
        commit: AuthoringCommit,
        attempt: EditAttempt,
        log: AuthoringLog,
    ) {
        database.inTransaction { transaction ->
            val relations = relationStore.prepare(plan.relations, transaction)
            plan.resources.forEach { (id, record) ->
                transaction
                    .query(
                        "UPSERT ONLY \$resource SET content = \$content;",
                        mapOf(
                            "resource" to id.surrealRecordId(),
                            "content" to encodeSkir(AuthoringRecord.serializer, record),
                        ),
                    ).take(0)
            }
            relationStore.apply(relations, transaction)
            plan.removedResources.forEach { id ->
                transaction.query("DELETE ONLY \$resource;", mapOf("resource" to id.surrealRecordId())).take(0)
            }
            transaction
                .query(
                    "CREATE ONLY \$commit SET position = \$position, caller_kind = \$kind, caller_id = \$id, submission = \$key, " +
                        "request = \$request, content = \$content;",
                    mapOf(
                        "commit" to RecordId("authoring_commit", commit.id.value),
                        "position" to commit.position,
                        "kind" to attempt.actor.principal.kind,
                        "id" to attempt.actor.principal.id,
                        "key" to attempt.key.value,
                        "request" to attempt.request,
                        "content" to AuthoringCommit.serializer.toJsonCode(commit),
                    ),
                ).take(0)
            // The boundary moves in the same transaction as the receipts it stands for, so no restart can find a
            // forgotten receipt in a window that still counts as open.
            transaction
                .query(
                    "UPDATE ONLY \$log SET position = \$position, retired = \$retired;",
                    mapOf("log" to LOG, "position" to log.position, "retired" to log.retired),
                ).take(0)
            transaction.query("DELETE authoring_commit WHERE position <= \$retired;", mapOf("retired" to log.retired)).take(0)
        }
    }

    private fun decode(content: String): AuthoringCommit = AuthoringCommit.serializer.fromJsonCode(content)
}
