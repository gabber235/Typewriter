package com.typewritermc.loader.artifact

import com.typewritermc.loader.api.artifact.SharedArtifactDescriptor
import com.typewritermc.loader.deployment.DeploymentSnapshot
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest

/**
 * Collects retention roots before blob garbage collection.
 *
 * Current and previous deployments, shared descriptors, accepted candidates, and rollout projections
 * protect their digests. The caller supplies a coherent view and coordinates concurrent publication.
 */
data class DigestProtectionState(
    val currentDeployment: DeploymentSnapshot?,
    val previousDeployment: DeploymentSnapshot?,
    val currentSharedArtifacts: Collection<SharedArtifactDescriptor>,
    val acceptedCandidateDigests: Set<ArtifactDigest>,
    val rolloutProjectionDigests: Set<ArtifactDigest>,
) {
    /** Returns the union of all caller supplied retention roots without inspecting storage. */
    fun protectedDigests(): Set<ArtifactDigest> =
        buildSet {
            currentDeployment?.content?.artifacts?.mapTo(this) { it.digest }
            previousDeployment?.content?.artifacts?.mapTo(this) { it.digest }
            currentSharedArtifacts.mapNotNullTo(this) { it.digest }
            addAll(acceptedCandidateDigests)
            addAll(rolloutProjectionDigests)
        }
}
