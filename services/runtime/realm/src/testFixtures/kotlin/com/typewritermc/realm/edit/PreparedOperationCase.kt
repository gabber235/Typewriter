package com.typewritermc.realm.edit

import com.typewritermc.realm.operation.RuntimeOperationPreparation
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.shouldBeCommitted
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId

/**
 * One operation an author prepares from the state they loaded, over [subjects] of [seed], and the link changes another
 * author may commit before the author confirms it: [namedEnd] changes the links at the end a read of the preparation
 * names, and [farEnd], given only when no read covers it, changes links at the other end alone.
 */
internal class PreparedOperationCase(
    val operation: String,
    val catalog: DefinitionCatalog,
    val seed: Map<ResourceId, AuthoringRecord>,
    val subjects: List<ResourceId>,
    val namedEnd: LinkChange,
    val farEnd: LinkChange? = null,
    val prepare: suspend RuntimeOperationPreparation.() -> Unit,
) {
    /** A link change another author commits, as an editor sends it, and what it does in words. */
    class LinkChange(
        val name: String,
        val intent: EditIntent,
    )

    /** The confirm's answer, with the saved resources just before and just after it. */
    class Confirm(
        val response: CommitPreparedEditResponse,
        val before: Map<ResourceId, AuthoringRecord>,
        val after: Map<ResourceId, AuthoringRecord>,
    )

    /** On a fresh realm, the author prepares the operation, another author commits [change], and the author confirms. */
    suspend fun confirmAfter(change: LinkChange): Confirm =
        RealmFixture.of(catalog, seed).use { realm ->
            val prepared = realm.asUser("author").operate(subjects, block = prepare)
            realm.commit(change.intent).shouldBeCommitted()
            val before = realm.resources
            val response = realm.commit(prepared)
            Confirm(response, before, realm.resources)
        }
}
