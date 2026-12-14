package com.typewritermc.loader.rollout

import com.typewritermc.imprint.ArtifactVersion
import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.deployment.DeploymentSnapshot
import com.typewritermc.services.libs.registrar.ServiceId
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import skirout.service.v1.rollout.ProjectionReference

/** Identifies the logical Realm whose hosts [RealmRollout] keeps on one deployment. */
@JvmInline
@Serializable
value class RealmId(
    val value: String,
)

/**
 * Records a snapshot accepted after rollout stability checks and the exact projection each host runs for it.
 *
 * The rollout converges a recorded host back to exactly its projection without choosing new artifact content or
 * needing the snapshot's manifests, as long as the host still has the basis the projection was made for; artifact
 * maintenance keeps the projection blobs alive.
 */
@Serializable
data class CommittedDeployment(
    val snapshot: DeploymentSnapshot,
    val projections: Map<ServiceId, RecordedProjection>,
)

/** One host's projection of a committed deployment and the [basis] it was made for. */
@Serializable
data class RecordedProjection(
    @Serializable(with = ProjectionReferenceAsSkirJson::class)
    val reference: ProjectionReference,
    val basis: ProjectionBasis,
)

/**
 * What a host's projection depends on besides the deployment: the host API, roles and enabled Paper plugins the host
 * announced. A recorded projection applies to a host only while it announces the same basis; otherwise the host is
 * projected again, so a plugin enabled or disabled at runtime reaches the source parts its engines load.
 */
@Serializable
data class ProjectionBasis(
    val hostApi: ArtifactVersion,
    val roles: Set<RuntimePlacement>,
    val plugins: Set<EnabledPlugin>,
)

/** Stores a [ProjectionReference] as its Skir JSON form, so the stored reference keeps every field of the contract. */
internal object ProjectionReferenceAsSkirJson : KSerializer<ProjectionReference> {
    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("com.typewritermc.loader.rollout.ProjectionReference", PrimitiveKind.STRING)

    override fun serialize(
        encoder: Encoder,
        value: ProjectionReference,
    ) = encoder.encodeString(ProjectionReference.serializer.toJsonCode(value))

    override fun deserialize(decoder: Decoder): ProjectionReference = ProjectionReference.serializer.fromJsonCode(decoder.decodeString())
}
