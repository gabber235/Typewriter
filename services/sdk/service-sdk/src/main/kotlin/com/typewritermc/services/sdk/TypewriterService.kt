package com.typewritermc.services.sdk

import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.registrar.CredentialStorage
import com.typewritermc.services.libs.registrar.ReadySession
import com.typewritermc.services.libs.registrar.RegistrarConfiguration
import com.typewritermc.services.libs.registrar.RegistrarResult
import com.typewritermc.services.libs.registrar.RegistrarSnapshot
import com.typewritermc.services.libs.registrar.RegistrarState
import com.typewritermc.services.libs.registrar.RegistrarStopResult
import com.typewritermc.services.libs.registrar.ServiceIo
import com.typewritermc.services.libs.registrar.ServiceRegistrar
import com.typewritermc.services.libs.registrar.koin.registrarModule
import com.typewritermc.services.libs.registrar.storage.FileCredentialStorage
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.utils.CoroutineDelayScheduler
import com.typewritermc.services.libs.utils.RetryPolicy
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow
import org.koin.core.KoinApplication
import org.koin.dsl.bind
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import java.nio.file.Path
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/**
 * Owns one service registrar and its isolated dependency injection application.
 *
 * Start waits for a ready organization binding. Communicators belong to a connection generation and must be
 * reacquired after replacement. Stop releases registrar resources and closes the application; the supplied parent
 * scope and telemetry remain caller owned.
 */
class TypewriterService private constructor(
    private val registrar: ServiceRegistrar,
    private val application: KoinApplication,
) {
    val states: StateFlow<RegistrarSnapshot> = registrar.states

    /** Starts registration and waits until the service has a confirmed organization binding. */
    suspend fun start(): RegistrarResult<ReadySession> {
        val start = registrar.start()
        if (start is RegistrarResult.Failure) return start
        return registrar.awaitReady()
    }

    /**
     * Borrows the communicator for the currently ready generation.
     *
     * Returns a typed failure when not ready. The caller must not close the borrowed communicator or assume it
     * remains current after a state change.
     */
    suspend fun communicator(): RegistrarResult<Communicator> {
        val ready =
            states.value.state as? RegistrarState.Ready
                ?: return RegistrarResult.Failure(
                    com.typewritermc.services.libs.registrar.RegistrarFailure
                        .Internal("service_not_ready"),
                )
        return registrar.communicatorFor(ready.connectionGeneration)
    }

    /** Borrows the communicator only when the supplied ready generation is still current. */
    suspend fun communicatorFor(connectionGeneration: Long): RegistrarResult<Communicator> = registrar.communicatorFor(connectionGeneration)

    /** Borrows the key value buckets only when the supplied ready generation is still current. */
    suspend fun bucketsFor(connectionGeneration: Long): RegistrarResult<com.typewritermc.services.libs.communicator.kv.KeyValueBuckets> =
        registrar.bucketsFor(connectionGeneration)

    /** Builds a replacement authorized runtime and returns its new connection generation. */
    suspend fun rotateAuthorization(): RegistrarResult<Long> = registrar.rotateAuthorization()

    /** Completes authorization handover by closing the retained previous generation. */
    suspend fun releaseAuthorizationRotation(connectionGeneration: Long): RegistrarResult<Unit> =
        registrar.releaseAuthorizationRotation(connectionGeneration)

    /** Stops registration and closes this service's dependency injection application. */
    suspend fun stop(): RegistrarStopResult {
        val result = registrar.stop()
        application.close()
        return result
    }

    companion object {
        /**
         * Creates a service with file backed identity storage and production registrar adapters, reaching outside the
         * process only through [io].
         */
        @JvmStatic
        fun create(
            configuration: RegistrarConfiguration,
            stateDirectory: Path,
            scope: CoroutineScope,
            telemetry: ServiceTelemetry,
            openTelemetry: OpenTelemetry,
            io: ServiceIo,
        ): TypewriterService {
            val application =
                koinApplication {
                    modules(
                        module {
                            single { openTelemetry }
                            single { telemetry }
                            single {
                                FileCredentialStorage(
                                    stateDirectory.resolve("service-identity.cbor"),
                                    io.files,
                                )
                            } bind
                                CredentialStorage::class
                        },
                        registrarModule(
                            configuration,
                            scope,
                            RetryPolicy.exponential(1.seconds, 30.seconds, jitterRatio = .2),
                            CoroutineDelayScheduler,
                            TimeSource.Monotonic,
                            io,
                        ),
                    )
                }
            return TypewriterService(application.koin.get(), application)
        }
    }
}
