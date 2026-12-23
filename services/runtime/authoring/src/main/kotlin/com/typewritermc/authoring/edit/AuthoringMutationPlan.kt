package com.typewritermc.authoring.edit

import com.typewritermc.authoring.SubmissionKey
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
