package com.typewritermc.loader.artifact

import com.typewritermc.imprint.ArtifactKind
import com.typewritermc.loader.deployment.DeploymentContent
import com.typewritermc.loader.deployment.DeploymentContentCodec
import com.typewritermc.loader.deployment.DeploymentGeneration
import com.typewritermc.loader.deployment.DeploymentSnapshot
import com.typewritermc.loader.testing.deploymentArtifact
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder

val DigestProtectionStateTest by testSuite {
    test("protects every artifact of the current and the previous deployment") {
        fun content(release: String) =
            DeploymentContent(
                realm = deploymentArtifact("typewritermc:realm", ArtifactKind.REALM, "realm $release"),
                primaryEngine = deploymentArtifact("typewritermc:paper", ArtifactKind.ENGINE, "paper $release"),
                panelEngine = deploymentArtifact("typewritermc:panel", ArtifactKind.ENGINE, "panel $release"),
                extensions = listOf(deploymentArtifact("typewritermc:extension", ArtifactKind.EXTENSION, "extension $release")),
            )

        fun snapshot(
            generation: Long,
            content: DeploymentContent,
        ) = DeploymentSnapshot(DeploymentGeneration(generation), DeploymentContentCodec.digest(content), content)

        val previous = content("previous")
        val current = content("current")

        val digests =
            DigestProtectionState(
                currentDeployment = snapshot(2, current),
                previousDeployment = snapshot(1, previous),
                currentSharedArtifacts = emptyList(),
                acceptedCandidateDigests = emptySet(),
                rolloutProjectionDigests = emptySet(),
            ).protectedDigests()

        digests shouldContainExactlyInAnyOrder
            listOf(current, previous).flatMap { selected ->
                (listOf(selected.realm, selected.primaryEngine, selected.panelEngine) + selected.extensions).map { it.digest }
            }
    }
}
