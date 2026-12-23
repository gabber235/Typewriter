package com.typewritermc.realm.operation

import com.typewritermc.operations.OperationInvocation
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.kernel.v1.resource_id.ResourceId
import com.typewritermc.types.ResourceId as AuthorResourceId

/**
 * Every resource the operation input field behind the candidate search [id] offers for the selection of [invocation],
 * unsaved edits included. The field's declared candidates and accepts check decide; the operation is never prepared to
 * find out.
 */
internal fun AuthoringView.acceptedCandidates(
    id: CapabilityId,
    invocation: OperationInvocation,
): Set<ResourceId> {
    val search = requireNotNull(catalog.operations.candidateSearch(id)) { "The catalog has no operation search ${id.value}." }
    require(search.operation in invocation.applicableIn(this, CapturedAuthoringReads(this))) {
        "The operation does not apply to the search selection."
    }
    val reads = CapturedAuthoringReads(this)
    return search.operation.guarded(reads) {
        search.field
            .acceptedCandidates(invocation.targets, RealmOperationReads(reads))
            .filterIsInstance<AuthorResourceId>()
            .map { it.toSkir() }
            .filterTo(linkedSetOf()) { it in resources }
    }
}
