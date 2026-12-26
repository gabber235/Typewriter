package com.typewritermc.realm.routes

import com.typewritermc.engine.authoring.AuthoringConnection
import com.typewritermc.engine.runtime.EngineDeployment
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.SessionSet
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactVersion
import com.typewritermc.imprint.COMMON_SOURCE_PART
import com.typewritermc.imprint.CommonExtensionSourcePart
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.loader.api.EngineImplementationArtifact
import com.typewritermc.loader.api.EngineImplementationTarget
import com.typewritermc.loader.api.HostedArtifact
import com.typewritermc.loader.api.HostedArtifactPackage
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeDirectories
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.HostedRuntimeIdentity
import com.typewritermc.loader.api.HostedSourcePart
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.realm.InMemorySharedArtifacts
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.testing.routes.FixtureBookTool
import com.typewritermc.testing.routes.FixtureGraphPage
import com.typewritermc.testing.routes.FixtureToolbox
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import org.koin.dsl.module
import java.nio.file.Files
import java.nio.file.Path

/**
 * Stages an engine as the service [serviceId] on [connection], the way the loader does, with an extension that declares
 * [FixtureBookTool]. Runs [use] on the tool the engine built, then closes the engine.
 */
internal suspend fun withStagedTool(
    connection: AuthoringConnection,
    serviceId: String,
    use: suspend (FixtureBookTool) -> Unit,
) {
    val opened = CompletableDeferred<FixtureBookTool>()
    val kind =
        module {
            single<SessionTimings> { SessionTimings.MINECRAFT }
            single<OnlineSessions> { SessionSet() }
            single<FixtureToolbox> {
                object : FixtureToolbox {
                    override fun opened(tool: FixtureBookTool) {
                        opened.complete(tool)
                    }
                }
            }
        }
    val directory = Files.createTempDirectory("staged-engine")
    try {
        val engine = EngineDeployment(kind).stage(engineDeployment(connection, serviceId, directory))
        try {
            // Staging builds every engine part before it returns.
            use(opened.getCompleted())
        } finally {
            engine.close()
        }
    } finally {
        directory.toFile().deleteRecursively()
    }
}

/** What the loader hands the engine `engine` of the service [serviceId], which keeps its state below [directory]. */
internal fun engineDeployment(
    connection: AuthoringConnection,
    serviceId: String,
    directory: Path,
): HostedDeploymentContext {
    val manifest =
        EngineManifest(
            id = ArtifactId("engine-core"),
            version = version,
            hostApi = VersionConstraint("^1"),
            runtimeEntrypointClass = EngineDeployment::class.java.name,
            directCapabilities = emptyList(),
            resolvedCapabilities = emptyList(),
            bundledComponents = emptyList(),
            contributions = emptyList(),
        )
    val target =
        EngineImplementationTarget(
            placement = RuntimePlacement.PRIMARY_ENGINE,
            engine = EngineImplementationArtifact(manifest.id, manifest.version, ArtifactDigest.sha256(byteArrayOf(1)), emptyList()),
            extensions = emptyList(),
        )
    // A packaged engine carries the core types in its own JAR. Here they come from the JAR they are built into.
    val extensions = listOf(RealmCatalog.extension("realm-route-fixtures", FixtureGraphPage::class), RealmCatalog.typewriterApi)
    return HostedDeploymentContext(
        identity = HostedRuntimeIdentity(serviceId, "realm", RuntimePlacement.PRIMARY_ENGINE, engineId = "engine"),
        directories = HostedRuntimeDirectories(directory.resolve("state"), directory.resolve("deployment")),
        artifacts =
            HostedArtifactPackage(
                HostedArtifact(RealmCatalog.engineCore.path, manifest),
                extensions.map { extension(it.artifact, it.path) },
                emptyList(),
            ),
        publicationTarget = target,
        engineImplementation = target,
        facts = emptyMap(),
        host = BrokerHost(connection),
    )
}

private val version = ArtifactVersion("1.0.0")

private fun extension(
    id: ArtifactId,
    path: Path,
) = HostedExtensionArtifact(
    id = id,
    path = path,
    manifest =
        ExtensionManifest(
            id = id,
            version = version,
            sourceParts = listOf(CommonExtensionSourcePart()),
            buildProvenance = emptyList(),
            contributions = emptyList(),
        ),
    sourceParts =
        listOf(COMMON_SOURCE_PART, "main").map {
            HostedSourcePart(it, SourcePartDisposition.Eligible(setOf(RuntimePlacement.PRIMARY_ENGINE)))
        },
)

/** A host that lends an engine [connection] and keeps no sessions. */
private class BrokerHost(
    connection: AuthoringConnection,
) : HostedRuntimeHost {
    override val messaging =
        MutableStateFlow<HostedMessagingSession?>(
            HostedMessagingSession(1, connection.organizationId, connection.communicator, UnreachableKeyValueBuckets),
        )
    override val openTelemetry: OpenTelemetry = OpenTelemetry.noop()
    override val sharedArtifacts: SharedArtifactAccess = InMemorySharedArtifacts()
    override val work = InFlightWork().of(WorkRuntime("engine"))
}
