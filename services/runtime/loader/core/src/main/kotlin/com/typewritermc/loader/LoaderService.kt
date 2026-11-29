package com.typewritermc.loader

import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.work.HostWork
import com.typewritermc.loader.work.HostedConnection
import com.typewritermc.loader.work.counted
import com.typewritermc.services.libs.registrar.ReadySession
import com.typewritermc.services.libs.registrar.RegistrarResult
import com.typewritermc.services.libs.registrar.RegistrarSnapshot
import com.typewritermc.services.libs.registrar.RegistrarState
import com.typewritermc.services.libs.registrar.RegistrarStopResult
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.sdk.TypewriterService
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow
import java.nio.file.Path

typealias LoaderServiceSnapshot = RegistrarSnapshot
typealias LoaderServiceResult<Value> = RegistrarResult<Value>

/**
 * Borrowed service access supplied to managed child deployments. Connections belong to registrar connection
 * generations and must be reacquired after reconnection. Messaging and shared artifacts are handed out only counted in
 * the work they are for, so nothing the host does through them escapes its count. The loader owns registration,
 * authorization rotation, and telemetry lifetime; child consumers use this surface without stopping the service.
 */
interface LoaderServiceConnection {
    val states: StateFlow<LoaderServiceSnapshot>
    val openTelemetry: OpenTelemetry
    val telemetry: ServiceTelemetry

    /** The messaging connection of [ready]'s generation, while that generation is ready. */
    suspend fun connectionFor(ready: RegistrarState.Ready): LoaderServiceResult<HostedConnection>

    suspend fun rotateAuthorization(): LoaderServiceResult<Long>

    suspend fun releaseAuthorizationRotation(connectionGeneration: Long): LoaderServiceResult<Unit>

    /** The shared artifacts of [realmId] this loader stores, each operation counted in [work]. */
    fun sharedArtifacts(
        realmId: String,
        work: WorkSource,
    ): SharedArtifactAccess
}

/**
 * Owner of registration and its messaging runtime for a loader lifetime. Start returns readiness or a typed
 * registrar failure; stop releases that runtime. Managed children receive [LoaderServiceConnection] so lifecycle
 * authority remains with the host.
 */
interface LoaderService : LoaderServiceConnection {
    val artifactBlobs: com.typewritermc.loader.artifact.FileDigestBlobStore

    suspend fun start(): RegistrarResult<ReadySession>

    suspend fun stop(): RegistrarStopResult
}

/**
 * Adapts [TypewriterService] to loader lifecycle and Realm scoped shared artifact access. Its stop operation
 * always invokes the additional cleanup callback, including when registrar shutdown throws. Telemetry ownership
 * stays with the enclosing loader application.
 */
class RegistrarLoaderService(
    override val artifactBlobs: com.typewritermc.loader.artifact.FileDigestBlobStore,
    private val service: TypewriterService,
    override val openTelemetry: OpenTelemetry,
    override val telemetry: ServiceTelemetry,
    private val sharedArtifactAccess: (String) -> SharedArtifactAccess,
    private val close: suspend () -> Unit = {},
) : LoaderService {
    override val states: StateFlow<RegistrarSnapshot> = service.states

    override suspend fun start(): RegistrarResult<ReadySession> = service.start()

    override suspend fun connectionFor(ready: RegistrarState.Ready): RegistrarResult<HostedConnection> {
        val generation = ready.connectionGeneration
        val communicator =
            when (val result = service.communicatorFor(generation)) {
                is RegistrarResult.Success -> result.value
                is RegistrarResult.Failure -> return result
            }
        val buckets =
            when (val result = service.bucketsFor(generation)) {
                is RegistrarResult.Success -> result.value
                is RegistrarResult.Failure -> return result
            }
        return RegistrarResult.Success(HostedConnection(generation, ready.session.binding.organizationId, communicator, buckets))
    }

    override suspend fun rotateAuthorization(): RegistrarResult<Long> = service.rotateAuthorization()

    override suspend fun releaseAuthorizationRotation(connectionGeneration: Long): RegistrarResult<Unit> =
        service.releaseAuthorizationRotation(connectionGeneration)

    override fun sharedArtifacts(
        realmId: String,
        work: WorkSource,
    ): SharedArtifactAccess = sharedArtifactAccess(realmId).counted(work)

    override suspend fun stop(): RegistrarStopResult =
        try {
            service.stop()
        } finally {
            close()
        }
}

/**
 * Creates a loader owned registration and messaging lifecycle for one host process: it runs in [scope], and its blob
 * store reads and writes its files on [io].
 */
fun interface LoaderServiceFactory {
    /** The service of the host in [workDirectory], running on [scope], with everything it does outside counted in [work]. */
    fun create(
        workDirectory: Path,
        scope: CoroutineScope,
        work: HostWork,
    ): LoaderService
}
