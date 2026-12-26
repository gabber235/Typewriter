package com.typewritermc.engine.paper

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.HostedArtifactManifest
import com.typewritermc.imprint.ImprintManifest
import com.typewritermc.imprint.archive.ImprintArchive
import com.typewritermc.loader.api.HostedArtifact
import com.typewritermc.loader.api.HostedArtifactPackage
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.HostedSourcePart
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.artifact.FileDigestBlobStore
import com.typewritermc.loader.deployment.HostDeploymentProjectionCodec
import com.typewritermc.loader.rollout.FileRolloutStateRepository
import com.typewritermc.loader.rollout.RealmId
import com.typewritermc.realm.testing.realmProviderArtifactsOf
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.DigestAlgorithm
import kotlinx.coroutines.Dispatchers
import java.nio.file.Files
import java.nio.file.Path

/**
 * The artifacts the stack's Realm loads, read from where its host keeps the artifacts of its Realm's committed
 * deployment: `STACK_REALM_HOST_ARTIFACTS`, which `cargo xtask e2e game` hands the test JVM. They are the Realm host's own
 * runtimes, the primary engine and the extensions it deployed, packaged as the host stages them for its Realm and
 * chosen as the Realm itself chooses them.
 */
internal suspend fun stackRealmArtifacts(): List<GeneratedProviderArtifact> =
    realmArtifacts(Path.of(stackValue("STACK_REALM_HOST_ARTIFACTS")), RealmId(stackValue("STACK_REALM")))

private suspend fun realmArtifacts(
    root: Path,
    realm: RealmId,
): List<GeneratedProviderArtifact> {
    val committed =
        checkNotNull(FileRolloutStateRepository(realm, root).committed()) {
            "the Realm host at $root has committed no deployment of ${realm.value}"
        }
    val blobs = FileDigestBlobStore(root, io = Dispatchers.IO)
    val projection =
        committed.projections.values
            .map { recorded ->
                HostDeploymentProjectionCodec.decode(
                    Files.readAllBytes(blobs.pathFor(ArtifactDigest(DigestAlgorithm.SHA_256, recorded.reference.blob.value))),
                )
            }.singleOrNull { projection -> projection.runtimes.any { it.placement == RuntimePlacement.REALM } }
            ?: error("the committed deployment of ${realm.value} at $root places its Realm on no single host")

    fun hosted(digest: ArtifactDigest): HostedArtifact<ImprintManifest> =
        blobs.pathFor(digest).let { path -> HostedArtifact(path, ImprintArchive.require(path)) }
    val runtimes = projection.runtimes.associateWith { hosted(it.artifact.digest) }
    val realmRuntime = runtimes.entries.single { it.key.placement == RuntimePlacement.REALM }.value
    return realmProviderArtifactsOf(
        HostedArtifactPackage(
            runtimeArtifact = HostedArtifact(realmRuntime.path, realmRuntime.manifest as HostedArtifactManifest),
            extensions =
                projection.extensions.map { extension ->
                    val artifact = hosted(extension.artifact.digest)
                    HostedExtensionArtifact(
                        id = extension.artifact.coordinate.id,
                        path = artifact.path,
                        manifest = artifact.manifest as ExtensionManifest,
                        // The Realm's placement keeps each part's disposition as the deployment resolved it.
                        sourceParts = extension.sourceParts.map { HostedSourcePart(it.name, it.disposition) },
                    )
                },
            catalogArtifacts = (runtimes.values + hosted(projection.publicationTarget.engine.digest)).distinctBy { it.path },
        ),
    )
}
