package com.typewritermc.loader

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactRequirement
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.deployment.PrimaryEngineTarget
import com.typewritermc.loader.deployment.RealmLoaderIntent
import com.typewritermc.loader.rollout.ArtifactHost
import com.typewritermc.loader.rollout.ArtifactHostAssignment
import com.typewritermc.loader.rollout.ArtifactHostAssignmentSource
import com.typewritermc.loader.rollout.BackendArtifactHostAssignmentSource
import com.typewritermc.loader.rollout.DesiredHostExecution
import com.typewritermc.loader.rollout.HostTopology
import com.typewritermc.loader.rollout.RealmEngines
import com.typewritermc.loader.rollout.RealmId
import com.typewritermc.loader.work.HostWork
import com.typewritermc.services.libs.registrar.RegistrarResult
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.koin.serviceTelemetryModule
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.sdk.OpenTelemetrySdk
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.withContext
import org.koin.core.KoinApplication
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import org.koin.dsl.onClose
import java.nio.file.Path

/**
 * Assembles and starts the shared artifact host for a process entrypoint. Registration supplies the durable service
 * identity before identity dependent workers start. Local Realm assignment overrides apply only to standalone.
 */
internal class ArtifactLoaderBootstrap(
    private val serviceFactory: LoaderServiceFactory,
    private val settings: LoaderSettings,
) : LoaderBootstrap {
    override suspend fun start(
        entrypoint: HostEntrypoint,
        workDirectory: Path,
        plugins: HostPlugins,
        scope: CoroutineScope,
    ): RunningHost {
        val work = InFlightWork()
        val hostWork = HostWork(work, settings.workDrain())
        // The registrar runs as the host's own work for its own subject; the host counts its own tasks itself.
        val service = serviceFactory.create(workDirectory, hostWork.serviceScope(scope), hostWork)
        val ready =
            when (val result = service.start()) {
                is RegistrarResult.Success -> result.value
                is RegistrarResult.Failure -> error("Loader service is unavailable: ${result.failure}")
            }
        val host =
            ArtifactHost(
                ready.identity.serviceId,
                workDirectory,
                service,
                assignments(entrypoint, service, work),
                hostWork,
                plugins,
                scope,
            )
        try {
            host.start()
        } catch (failure: Throwable) {
            withContext(NonCancellable) {
                try {
                    host.stop()
                } catch (cleanupFailure: Throwable) {
                    failure.addSuppressed(cleanupFailure)
                }
            }
            throw failure
        }
        return RunningHost(service, host::stop)
    }

    private fun assignments(
        entrypoint: HostEntrypoint,
        service: com.typewritermc.loader.LoaderService,
        work: InFlightWork,
    ): ArtifactHostAssignmentSource {
        val panelEngine =
            ArtifactRequirement(
                ArtifactId(settings.get("TYPEWRITER_PANEL_ENGINE_ID", "typewritermc:panel")),
                VersionConstraint(settings.get("TYPEWRITER_PANEL_ENGINE_VERSION", "^1")),
            )
        val localRealmId = settings.getOrNull("TYPEWRITER_LOCAL_REALM_ID")
        if (entrypoint != HostEntrypoint.STANDALONE || localRealmId == null) {
            return BackendArtifactHostAssignmentSource(service, panelEngine, entrypoint, work)
        }
        return ArtifactHostAssignmentSource {
            val realmId = RealmId(localRealmId)
            val execution =
                DesiredHostExecution(
                    revision = null,
                    assignment =
                        ArtifactHostAssignment(
                            realmId = realmId,
                            roles = RuntimePlacement.entries.toSet(),
                            primaryEngine =
                                PrimaryEngineTarget(
                                    ArtifactId(settings.get("TYPEWRITER_PRIMARY_ENGINE_ID", "typewritermc:paper")),
                                    VersionConstraint(settings.get("TYPEWRITER_PRIMARY_ENGINE_VERSION", "^1")),
                                ),
                            intent = RealmLoaderIntent(panelEngine),
                            // No topology runs this host, so its engine is named after the Realm alone.
                            engineInstance = "local.$localRealmId",
                        ),
                )
            // Without a topology no other host can have an engine of this Realm.
            flowOf(HostTopology(execution, RealmEngines(realmId, revision = 0, engines = emptyMap())))
        }
    }
}

/**
 * Owns the loader dependency injection container and telemetry SDK for one entrypoint. Its bootstrap creates
 * running hosts using entrypoint supplied directories and coroutine scopes. Close the running host first so
 * runtime shutdown can still use these dependencies and emit telemetry.
 */
class LoaderApplication internal constructor(
    private val application: KoinApplication,
    val bootstrap: LoaderBootstrap,
    val telemetry: ServiceTelemetry,
) : AutoCloseable {
    override fun close() {
        application.close()
    }
}

/**
 * Creates an isolated loader application from process settings and a host supplied logging destination. The
 * returned application owns its telemetry SDK and dependency container; the caller owns closing it after host
 * shutdown.
 */
fun loaderApplication(logOutput: LoaderLogOutput): LoaderApplication {
    val settings = LoaderSettings.system()
    return loaderApplication(settings, loaderOpenTelemetry(logOutput, settings.telemetryConfiguration()))
}

/** Assembles the loader application around [openTelemetry], which the application flushes and shuts down on close. */
internal fun loaderApplication(
    settings: LoaderSettings,
    openTelemetry: OpenTelemetrySdk,
): LoaderApplication {
    val application =
        koinApplication {
            modules(
                module {
                    single<OpenTelemetry> { openTelemetry } onClose { it?.let(::closeLoaderOpenTelemetry) }
                    single { settings.registrarConfiguration() }
                    single<LoaderServiceFactory> {
                        DefaultLoaderServiceFactory(get(), get(), get(), settings.registrationTokenFile())
                    }
                    single<LoaderBootstrap> { ArtifactLoaderBootstrap(get(), settings) }
                },
                serviceTelemetryModule("com.typewritermc.loader", LOADER_VERSION),
            )
        }
    return LoaderApplication(application, application.koin.get(), application.koin.get())
}
