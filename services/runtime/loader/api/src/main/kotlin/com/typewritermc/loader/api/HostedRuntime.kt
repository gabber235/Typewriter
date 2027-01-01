package com.typewritermc.loader.api

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactVersion
import com.typewritermc.imprint.CapabilityManifest
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.HostedArtifactManifest
import com.typewritermc.imprint.ImprintManifest
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.RuntimeWork
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import java.nio.file.Path
import java.security.MessageDigest

/**
 * Identifies a runtime role within a host projection.
 *
 * A Realm host can also run a panel engine, and primary engines may run on other hosts. Placement is independent
 * of artifact identity.
 */
@Serializable
enum class RuntimePlacement {
    REALM,
    PANEL_ENGINE,
    PRIMARY_ENGINE,
}

/**
 * Supplies one staged runtime with its identity, storage locations, artifact package, and host capabilities.
 *
 * The loader constructs this context from a resolved host projection. Host services are borrowed and outlive an
 * individual activation; the runtime owns only resources it creates.
 */
data class HostedDeploymentContext(
    val identity: HostedRuntimeIdentity,
    val directories: HostedRuntimeDirectories,
    val artifacts: HostedArtifactPackage,
    val publicationTarget: EngineImplementationTarget,
    val engineImplementation: EngineImplementationTarget?,
    val facts: Map<String, String>,
    val host: HostedRuntimeHost,
)

/**
 * Identifies one artifact that contributes executable code to a selected engine implementation.
 *
 * The digest names the exact artifact bytes. Source parts are sorted and include only the parts selected for the
 * target engine. The engine artifact itself has no source parts because the whole engine is executable.
 */
@Serializable
data class EngineImplementationArtifact(
    val id: ArtifactId,
    val version: ArtifactVersion,
    val digest: ArtifactDigest,
    val sourceParts: List<String>,
) {
    init {
        require(sourceParts == sourceParts.sorted().distinct()) {
            "Engine implementation source parts must be sorted and unique."
        }
    }
}

/**
 * Carries the primary engine identity and every exact artifact input used by that implementation.
 *
 * Realm and remote engine runtimes receive the same value from one deployment projection. The fingerprint is
 * therefore independent of host placement and can safely fence compiled content at both publication and engine
 * application.
 */
@Serializable
data class EngineImplementationTarget(
    val placement: RuntimePlacement,
    val engine: EngineImplementationArtifact,
    val extensions: List<EngineImplementationArtifact>,
) {
    init {
        require(placement == RuntimePlacement.PRIMARY_ENGINE || placement == RuntimePlacement.PANEL_ENGINE) {
            "An engine implementation must identify an engine placement."
        }
        require(engine.sourceParts.isEmpty()) { "The engine implementation input represents the whole artifact." }
        require(extensions == extensions.sortedBy { it.id.value }) {
            "Engine implementation extensions must be sorted by artifact identity."
        }
        require(extensions.map { it.id }.distinct().size == extensions.size) {
            "Engine implementation extensions must have unique artifact identities."
        }
        require(extensions.all { it.sourceParts.isNotEmpty() }) {
            "An engine implementation extension must contribute at least one source part."
        }
    }

    fun fingerprint(): String {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.updateFramed(placement.name)
        digest.updateArtifact(engine)
        extensions.forEach(digest::updateArtifact)
        return digest.digest().toHexString()
    }
}

private fun MessageDigest.updateArtifact(artifact: EngineImplementationArtifact) {
    updateFramed(artifact.id.value)
    updateFramed(artifact.version.value)
    updateFramed(artifact.digest.algorithm.name)
    updateFramed(artifact.digest.value)
    updateFramed(artifact.sourceParts.size.toString())
    artifact.sourceParts.forEach(::updateFramed)
}

private fun MessageDigest.updateFramed(value: String) {
    val bytes = value.encodeToByteArray()
    update((bytes.size ushr 24).toByte())
    update((bytes.size ushr 16).toByte())
    update((bytes.size ushr 8).toByte())
    update(bytes.size.toByte())
    update(bytes)
}

/**
 * Separates the physical host, logical Realm, placement, and engine identity of one runtime.
 *
 * Use the Realm id for Realm routing and the service id for participant coordination. [engineId] is the identity an
 * engine runs as in its Realm, and null for the Realm itself: the topology engine instance id for a primary engine,
 * [panelEngineIdOf] for the Realm's panel engine, and `local.<realm id>` for a host running without topology.
 */
data class HostedRuntimeIdentity(
    val serviceId: String,
    val realmId: String,
    val placement: RuntimePlacement,
    val engineId: String?,
)

/** The identity the panel engine of the Realm [realmId] runs as. */
fun panelEngineIdOf(realmId: String): String = "panel.$realmId"

/**
 * Provides runtime state and deployment paths chosen by the loader.
 *
 * State is kept separately from the deployment workspace so replacing an artifact need not discard runtime data.
 * The context itself does not create directories or manage their cleanup.
 */
data class HostedRuntimeDirectories(
    val state: Path,
    val deployment: Path,
)

/**
 * Separates executable artifacts from the complete manifest catalog. On the Realm's host, [catalogArtifacts] holds the
 * deployment's primary engine even when only other hosts run it.
 *
 * Consumers must still apply domain and placement rules when loading generated contributions. Every artifact carries
 * the manifest decoded from its materialized bytes.
 */
data class HostedArtifactPackage(
    val runtimeArtifact: HostedArtifact<HostedArtifactManifest>,
    val extensions: List<HostedExtensionArtifact>,
    val catalogArtifacts: List<HostedArtifact<ImprintManifest>>,
)

/** A materialized artifact path paired with the manifest read from those exact bytes. */
data class HostedArtifact<out Manifest : ImprintManifest>(
    val path: Path,
    val manifest: Manifest,
)

/**
 * Carries one extension artifact and the loader resolved source part dispositions.
 *
 * Eligibility belongs to source parts rather than the entire JAR.
 */
data class HostedExtensionArtifact(
    val id: ArtifactId,
    val path: Path,
    val manifest: ExtensionManifest,
    val sourceParts: List<HostedSourcePart>,
) {
    init {
        require(manifest.id == id) {
            "Hosted extension $id does not match its manifest identity ${manifest.id}."
        }
    }
}

data class HostedSourcePart(
    val name: String,
    val disposition: SourcePartDisposition,
)

/**
 * Records placement eligibility or explicit exclusion reasons for an extension source part.
 *
 * Eligible placement sets and ineligible reason lists must be nonempty. This metadata allows unavailable parts to
 * remain visible to catalog consumers.
 */
@Serializable
sealed interface SourcePartDisposition {
    @Serializable
    data class Eligible(
        val placements: Set<RuntimePlacement>,
    ) : SourcePartDisposition {
        init {
            require(placements.isNotEmpty()) { "An eligible source part requires at least one runtime placement." }
        }
    }

    @Serializable
    data class Ineligible(
        val reasons: List<String>,
    ) : SourcePartDisposition {
        init {
            require(reasons.isNotEmpty()) { "An ineligible source part must explain why it is unavailable." }
        }
    }
}

/**
 * Borrows the communicator and the key value buckets of one organization bound host connection generation.
 *
 * The id distinguishes replacements. Runtime subscriptions must be recreated when the host emits a new session;
 * consumers must not close this shared communicator. The buckets reach only what the host's grants allow, such as
 * its own Realm's sessions bucket.
 */
data class HostedMessagingSession(
    val id: Long,
    val organizationId: String,
    val communicator: Communicator,
    val buckets: com.typewritermc.services.libs.communicator.kv.KeyValueBuckets,
)

private val unknownEngines = MutableStateFlow<Map<String, String>?>(null).asStateFlow()

private val unknownServers = MutableStateFlow<Map<String, GameServer>?>(null).asStateFlow()

/**
 * One game server a Realm's topology lists. Creators know it by [name]. It is [connected] unless its host stopped
 * answering the Realm's host.
 */
data class GameServer(
    val name: String,
    val connected: Boolean,
)

/**
 * Exposes loader owned capabilities across the runtime class loader boundary.
 *
 * A null [messaging] value means no usable session is available. Runtime code must observe replacement sessions
 * rather than retaining a communicator indefinitely. Telemetry and shared artifact access remain host owned.
 *
 * Every outbound operation through [messaging] and [sharedArtifacts] counts in [work] until its result is back with
 * its caller; a runtime runs its own tasks on a dispatcher that counts them there as well.
 */
interface HostedRuntimeHost {
    val publicationRetention: com.typewritermc.loader.api.artifact.PublicationBlobRetention?
        get() = null

    /**
     * Which entry types the engines of this host's Realm run, current with each pass of the Realm's rollout. Only the
     * Realm's host learns it; on every other host it stays unknown.
     */
    val engineCoverage: StateFlow<EngineCoverage>
        get() = EngineCoverage.unknown

    /**
     * Every engine attached to this host's Realm, on whichever host and whether or not it runs now, with the id of the
     * service that runs it. It is null until the topology is known. Only the Realm's host learns it; on every other
     * host it stays null.
     */
    val attachedEngines: StateFlow<Map<String, String>?>
        get() = unknownEngines

    /**
     * The game servers of this host's Realm, each by the id of the engine it runs: every one the topology lists, whether
     * or not it runs now. The panel engine is none of them. It is null until the topology is known, and on any host but
     * the Realm's.
     */
    val gameServers: StateFlow<Map<String, GameServer>?>
        get() = unknownServers

    val messaging: StateFlow<HostedMessagingSession?>
    val openTelemetry: OpenTelemetry
    val sharedArtifacts: SharedArtifactAccess

    /** The work this runtime begins in its host, which its tasks and outbound operations count in. */
    val work: RuntimeWork
}

/**
 * Manifest selected entry point for staging a hosted artifact.
 *
 * The loader instantiates the class named by the runtime manifest. A successful [stage] transfers the returned
 * runtime to the loader; failure must release resources acquired before returning.
 */
interface HostedRuntimeEntrypoint {
    suspend fun stage(context: HostedDeploymentContext): StagedHostedRuntime
}

/**
 * Defines the lifecycle controlled by the loader rollout participant.
 *
 * Staging precedes activation. Quiesce releases active behavior while keeping enough state to resume during
 * rollback; close retires the runtime permanently. Implementations report health separately from command
 * completion. The lifecycle owner serializes calls; concurrency and repeat call guarantees are implementation
 * specific.
 */
interface StagedHostedRuntime {
    val health: StateFlow<RuntimeHealth>

    /**
     * Starts the staged runtime and acquires activation resources.
     *
     * Return only after activation setup has completed; ongoing failures should be reflected in [health].
     * Exceptions fail the rollout command.
     */
    suspend fun activate()

    /**
     * Stops active behavior while retaining deployment resources needed by [resume].
     *
     * The loader uses this boundary before activating a replacement and may resume the prior runtime if
     * replacement fails.
     */
    suspend fun quiesce()

    /**
     * Restores behavior after quiescing during a rollout or rollback.
     *
     * Implementations may build a fresh activation scope; callers must not retain resources from the previous
     * activation.
     */
    suspend fun resume()

    /**
     * Releases resources owned by this runtime before its class loader is closed.
     *
     * Borrowed host services remain owned by the loader.
     */
    suspend fun close()
}

/**
 * Reports staged, healthy, or unhealthy runtime state to rollout supervision.
 *
 * Healthy reflects the implementation health contract; it does not by itself establish end to end content
 * execution.
 */
sealed interface RuntimeHealth {
    data object Staged : RuntimeHealth

    data object Healthy : RuntimeHealth

    data class Unhealthy(
        val reason: String,
    ) : RuntimeHealth
}

/**
 * Which entry types the engines of one Realm run: its panel engine and every present primary engine. [unrun] names each
 * entry type no engine runs with every distinct thing its handling source parts need, each phrased to follow "it", such
 * as "needs the Vault plugin". An entry type it does not name runs on some engine, is pure data no part handles, or is
 * not known yet, as every type is before the Realm's host first resolves its deployment.
 */
data class EngineCoverage(
    val unrun: Map<EntryTypeId, List<String>>,
) {
    companion object {
        /** Nothing known yet: what a Realm holds before its host reports. */
        val UNKNOWN = EngineCoverage(emptyMap())

        /** The coverage of a host that never learns it: every host but the Realm's. */
        val unknown: StateFlow<EngineCoverage> = MutableStateFlow(UNKNOWN).asStateFlow()
    }
}
