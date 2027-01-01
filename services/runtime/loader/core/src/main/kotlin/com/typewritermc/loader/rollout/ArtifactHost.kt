package com.typewritermc.loader.rollout

import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ImprintManifest
import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.HostPlugins
import com.typewritermc.loader.LoaderService
import com.typewritermc.loader.api.EngineCoverage
import com.typewritermc.loader.api.GameServer
import com.typewritermc.loader.api.HOST_API_VERSION
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.panelEngineIdOf
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.artifact.ArtifactInboxReconciler
import com.typewritermc.loader.artifact.DigestProtectionState
import com.typewritermc.loader.artifact.FileCandidateRepository
import com.typewritermc.loader.artifact.StableRealmArtifactRoutes
import com.typewritermc.loader.artifact.VerifiedArtifactCache
import com.typewritermc.loader.artifact.toApi
import com.typewritermc.loader.artifactSpan
import com.typewritermc.loader.deployment.CandidateIndex
import com.typewritermc.loader.deployment.DeploymentContent
import com.typewritermc.loader.deployment.PrimaryEngineTarget
import com.typewritermc.loader.deployment.RealmDeploymentSelection
import com.typewritermc.loader.deployment.RealmLoaderIntent
import com.typewritermc.loader.deployment.ResolutionResult
import com.typewritermc.loader.deployment.resolveDeployment
import com.typewritermc.loader.runtime.HostedRuntimeLoader
import com.typewritermc.loader.work.HostWork
import com.typewritermc.loader.work.HostedConnection
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.services.libs.communicator.router.CommunicatorRouter
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.registrar.RegistrarResult
import com.typewritermc.services.libs.registrar.RegistrarState
import com.typewritermc.services.libs.registrar.ServiceId
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import skirout.service.v1.rollout.ParticipantStatus
import skirout.service.v1.rollout.RealmHostPresence
import java.nio.file.Path
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.seconds

/**
 * Describes the Realm and roles assigned to a loader host.
 *
 * A Realm role requires a primary engine target and panel engine intent for deployment coordination. A primary engine
 * role requires the [engineInstance] it runs as: the topology engine instance id, or `local.<realm id>` for a host
 * running without topology.
 */
data class ArtifactHostAssignment(
    val realmId: RealmId,
    val roles: Set<RuntimePlacement>,
    val primaryEngine: PrimaryEngineTarget? = null,
    val intent: RealmLoaderIntent? = null,
    val engineInstance: String? = null,
) {
    init {
        if (RuntimePlacement.REALM in roles) {
            requireNotNull(primaryEngine) { "A Realm host assignment requires a primary engine target." }
            requireNotNull(intent) { "A Realm host assignment requires Realm loader intent." }
        }
        if (RuntimePlacement.PRIMARY_ENGINE in roles) {
            requireNotNull(engineInstance) { "A primary engine assignment requires the engine instance it runs as." }
        }
    }

    /** The engine identity a runtime of [placement] runs as in this Realm, or null for the Realm itself. */
    fun engineIdOf(placement: RuntimePlacement): String? =
        when (placement) {
            RuntimePlacement.REALM -> null
            RuntimePlacement.PANEL_ENGINE -> panelEngineIdOf(realmId.value)
            RuntimePlacement.PRIMARY_ENGINE -> engineInstance
        }

    /**
     * Every engine attached to the Realm this host runs, with the service that runs it: those [listed] by the topology
     * and those of this host, [service], such as its panel engine. It is null when another host runs the Realm, and
     * while nothing is known about it.
     */
    fun attachedEngines(
        service: ServiceId,
        listed: RealmEngines?,
    ): Map<String, String>? {
        if (RuntimePlacement.REALM !in roles || listed == null || listed.realmId != realmId) return null
        return listed.engines.mapValues { it.value.service } + roles.mapNotNull(::engineIdOf).associateWith { service.value }
    }

    /**
     * The game servers of the Realm this host runs, by the engine each runs: those [listed] by the topology and this
     * host's own when nothing lists it. [present] is the services whose hosts answer, or null while nobody was asked, and
     * then no server counts as gone. It is null when another host runs the Realm, and while nothing is known about it.
     */
    fun gameServers(
        listed: RealmEngines?,
        present: Set<ServiceId>?,
    ): Map<String, GameServer>? {
        if (RuntimePlacement.REALM !in roles || listed == null || listed.realmId != realmId) return null
        val own = roles.filter { it == RuntimePlacement.PRIMARY_ENGINE }.mapNotNull(::engineIdOf)
        return own.associateWith { GameServer("this server", connected = true) } +
            listed.engines.mapValues { (_, engine) ->
                GameServer(engine.name, present == null || ServiceId(engine.service) in present)
            }
    }
}

/**
 * Streams the topology of this host, including explicit removal assignments.
 *
 * The artifact host owns applying changes and releasing prior assignment resources.
 */
fun interface ArtifactHostAssignmentSource {
    fun assignments(): Flow<HostTopology>
}

/**
 * Coordinates registration, inbox imports, assignments, messaging, and hosted rollouts.
 *
 * Assignment and session replacement share a lifecycle mutex. Assignment changes rotate authorization; selected
 * transient registrar states retain a valid hosted session. Background jobs and assignment resources are released
 * through [stop]. While started, the host exports its [work] in flight as a metric; it drains that work for at most
 * its bound before it closes its runtimes, as each rollout does for the runtimes it replaces. Each presence answer
 * reports the host's enabled [plugins], and a runtime that loads a part using one of them reaches that plugin's classes.
 *
 * The host is the loader's composition root: each collaborator backs one of the parts it coordinates.
 */
@Suppress("LongParameterList")
class ArtifactHost(
    private val serviceId: ServiceId,
    private val workDirectory: Path,
    private val service: LoaderService,
    private val assignments: ArtifactHostAssignmentSource,
    private val work: HostWork,
    private val plugins: HostPlugins,
    scope: CoroutineScope,
) {
    private val scope = work.scope(scope, "host")
    private val artifactsRoot = workDirectory.resolve("artifacts")
    private val localBlobs = service.artifactBlobs
    private val candidates = FileCandidateRepository(artifactsRoot)
    private val inbox =
        ArtifactInboxReconciler(
            artifactsRoot,
            localBlobs,
            candidates,
            telemetry = service.telemetry,
        )
    private val lifecycle = Mutex()
    private var latestConnection: HostedConnection? = null
    private val execution =
        HostExecutionOwner { assignment -> AssignmentRuntime(assignment) }
    private val desiredExecution = MutableStateFlow<DesiredHostExecution?>(null)

    /** Kept apart from the execution, since an engine on another host must not restart anything here. */
    private val realmEngines = MutableStateFlow<RealmEngines?>(null)
    private val executionReporter = BackendHostExecutionReporter()
    private var reconciliationJob: Job? = null
    private val pendingAuthorizationReleases = linkedSetOf<Long>()
    private var authorizedExecution: DesiredHostExecution? = null
    private var inboxJob: Job? = null
    private var assignmentJob: Job? = null
    private var sessionJob: Job? = null
    private var workMetric: AutoCloseable? = null

    suspend fun start() {
        workMetric = work.exportTo(service.telemetry)
        withContext(work.io) { inbox.reconcile() }
        inboxJob = scope.launch(CoroutineName("inbox")) { inbox.run(work.waits) }
        sessionJob =
            scope.launch(CoroutineName("session")) {
                service.states.collect {
                    while (true) {
                        try {
                            lifecycle.withLock {
                                val state = service.states.value.state
                                val connection = (state as? RegistrarState.Ready)?.let { service.connectionFor(it).requireSuccess() }
                                if (connection == null && !state.invalidatesHostedMessagingSession()) return@withLock
                                latestConnection = connection
                                execution.replaceSession(connection)
                            }
                            break
                        } catch (failure: Throwable) {
                            failure.rethrowExceptional()
                            // A retry after a failed session replacement: no player's work waits on it.
                            @Suppress("ForbiddenMethodCall/loaderWaits")
                            delay(1.seconds)
                        }
                    }
                }
            }
        assignmentJob =
            scope.launch(CoroutineName("assignments")) {
                assignments.assignments().collect {
                    realmEngines.value = it.engines
                    desiredExecution.value = it.execution
                }
            }
        reconciliationJob =
            scope.launch(CoroutineName("reconciliation")) {
                while (true) {
                    val desired = desiredExecution.value
                    if (desired != null) {
                        try {
                            lifecycle.withLock {
                                if (execution.isApplied(desired) && pendingAuthorizationReleases.isEmpty() &&
                                    !execution.needsReport(desired, latestConnection?.id)
                                ) {
                                    return@withLock
                                }
                                service.telemetry.artifactSpan(
                                    "artifact.assignment.lifecycle",
                                    "artifact-assignment-lifecycle-failed",
                                ) { span ->
                                    span?.annotate {
                                        attribute("service.id", serviceId.value)
                                        attribute("host.expected_revision", desired.revision?.value ?: 0L)
                                        attribute("realm.id", desired.assignment?.realmId?.value ?: "unassigned")
                                        attribute(
                                            "host.roles",
                                            desired.assignment
                                                ?.roles
                                                ?.sortedBy(RuntimePlacement::name)
                                                ?.joinToString(",") ?: "none",
                                        )
                                    }
                                    if (!execution.isApplied(desired)) replaceExecution(desired)
                                    releasePendingAuthorization()
                                    if (desiredExecution.value == desired) {
                                        execution.report(desired, latestConnection?.id) { observation ->
                                            executionReporter.report(observation, requireNotNull(latestConnection).session(work.inFlight))
                                        }
                                    }
                                }
                            }
                        } catch (failure: Throwable) {
                            failure.rethrowExceptional()
                        }
                    }
                    // The reconciliation loop's period: no player's work waits on it.
                    @Suppress("ForbiddenMethodCall/loaderWaits")
                    delay(1.seconds)
                }
            }
    }

    private suspend fun replaceExecution(desired: DesiredHostExecution) {
        if (authorizedExecution != desired) {
            if (execution.hasRuntime || desired.assignment != null) {
                pendingAuthorizationReleases += service.rotateAuthorization().requireSuccess()
            }
            authorizedExecution = desired
        }
        val ready = service.states.value.state as? RegistrarState.Ready
        if (ready != null) {
            latestConnection = service.connectionFor(ready).requireSuccess()
        } else if (pendingAuthorizationReleases.isNotEmpty()) {
            error("Authorization rotation did not produce a ready session.")
        }
        execution.apply(desired, latestConnection)
    }

    private suspend fun releasePendingAuthorization() {
        val iterator = pendingAuthorizationReleases.iterator()
        while (iterator.hasNext()) {
            service.releaseAuthorizationRotation(iterator.next()).requireSuccess()
            iterator.remove()
        }
    }

    suspend fun stop() {
        assignmentJob?.cancelAndJoin()
        reconciliationJob?.cancelAndJoin()
        sessionJob?.cancelAndJoin()
        lifecycle.withLock {
            work.drain("shutdown", service.telemetry)
            execution.close()
            releasePendingAuthorization()
            latestConnection = null
        }
        inboxJob?.cancelAndJoin()
        assignmentJob = null
        sessionJob = null
        reconciliationJob = null
        inboxJob = null
        workMetric?.close()
        workMetric = null
        service.stop().requireSuccess()
    }

    /** What this host runs for one [assignment], from the host's own resources. */
    private inner class AssignmentRuntime(
        override val assignment: ArtifactHostAssignment,
    ) : HostAssignmentRuntime {
        private val telemetry = service.telemetry
        private val realmHost = RuntimePlacement.REALM in assignment.roles

        @Volatile
        override var status: ParticipantStatus? = null
            private set

        private val publicationRetention =
            if (RuntimePlacement.REALM in assignment.roles) {
                localBlobs.publicationRetention(assignment.realmId.value)
            } else {
                null
            }

        /** How this assignment reaches its Realm's shared artifacts, counted in the work that reaches them. */
        private val sharedArtifacts = realmSharedArtifacts(assignment.realmId.value, realmHost, service::sharedArtifacts)

        /** What the engines of this Realm run, as this host's rollout last found it; only a Realm host learns it. */
        private val engineCoverage = MutableStateFlow(EngineCoverage.UNKNOWN)

        private val attachedEngines = MutableStateFlow(assignment.attachedEngines(serviceId, realmEngines.value))
        private val engineFollower =
            scope.launch(CoroutineName("attached engines")) {
                // What is known stays while the topology says nothing about this Realm any more.
                realmEngines.collect { listed -> assignment.attachedEngines(serviceId, listed)?.let { attachedEngines.value = it } }
            }

        /** The services whose hosts the rollout last found present; only a Realm host learns it. */
        private val presentServices = MutableStateFlow<Set<ServiceId>?>(null)
        private val gameServers = MutableStateFlow(assignment.gameServers(realmEngines.value, presentServices.value))
        private val serverFollower =
            scope.launch(CoroutineName("game servers")) {
                realmEngines
                    .combine(presentServices, assignment::gameServers)
                    .collect { servers -> servers?.let { gameServers.value = it } }
            }

        /** The host as each staged runtime sees it, each taking its own session from the current connection. */
        private val runtimeHosts =
            SessionRuntimeHosts(
                work,
                sharedArtifacts,
                service.openTelemetry,
                publicationRetention,
                engineCoverage.asStateFlow(),
                attachedEngines.asStateFlow(),
                gameServers.asStateFlow(),
            )

        // The host's own reads of shared artifacts, to stage, serve and maintain them, count as its own work.
        private val ownSharedArtifacts = sharedArtifacts(work.inFlight, runtimeHosts.connection)
        private val projections = BlobProjectionRepository(ownSharedArtifacts)
        private val participant =
            AssignmentPlace(serviceId, assignment, workDirectory).let { place ->
                HostRolloutParticipant(
                    place,
                    ProjectionStager(
                        place,
                        runtimeHosts,
                        projections,
                        VerifiedArtifactCache(ownSharedArtifacts, localBlobs),
                        HostedRuntimeLoader(plugins = plugins),
                        telemetry = telemetry,
                    ),
                    ParticipantListener { changed -> status = changed },
                    scope,
                    telemetry = telemetry,
                )
            }
        private val rolloutState =
            if (RuntimePlacement.REALM in assignment.roles) FileRolloutStateRepository(assignment.realmId, artifactsRoot) else null
        private var router: CommunicatorRouter? = null
        private var coordinator: Job? = null
        private val maintenance: Job? =
            if (!realmHost) {
                null
            } else {
                scope.launch(CoroutineName("artifact maintenance")) {
                    while (true) {
                        maintainArtifacts()
                        // Hourly maintenance: no player's work waits on it.
                        @Suppress("ForbiddenMethodCall/loaderWaits")
                        delay(1.hours)
                    }
                }
            }

        override suspend fun replaceSession(connection: HostedConnection?) {
            if (runtimeHosts.connection.value?.id == connection?.id && (connection != null || router == null)) return
            coordinator?.cancelAndJoin()
            coordinator = null
            router?.stop()?.requireSuccess("replace")
            router = null
            runtimeHosts.follow(null)
            val own = connection?.session(work.inFlight)
            router = own?.let(::createRouter)
            router?.start()?.requireSuccess("start")
            runtimeHosts.follow(connection)
            coordinator =
                own?.takeIf { rolloutState != null }?.let { current ->
                    scope.launch(CoroutineName("deployment coordination")) {
                        coordinateDeployments(current, requireNotNull(rolloutState))
                    }
                }
        }

        private fun createRouter(session: HostedMessagingSession): CommunicatorRouter {
            val artifactAddress = session.realmScope()
            val routes =
                communicatorRoutes {
                    RolloutHostRoutes(
                        presence = {
                            RealmHostPresence(
                                serviceId = serviceId.value,
                                hostApi = HOST_API_VERSION,
                                assignedRoles = assignment.roles.map { it.toSkir() },
                                plugins = plugins.enabled().map { it.toSkir() },
                            )
                        },
                        participant = participant,
                    ).register(this, artifactAddress)
                    if (RuntimePlacement.REALM in assignment.roles) {
                        StableRealmArtifactRoutes(ownSharedArtifacts).register(this, artifactAddress)
                    }
                }
            return session.communicator.createRouter(routes, scope)
        }

        private suspend fun coordinateDeployments(
            session: HostedMessagingSession,
            state: FileRolloutStateRepository,
        ): Nothing {
            val realmScope = session.realmScope()
            RealmRollout(
                assignment.realmId,
                ProbedRealmMembership(CommunicatorPresenceProbe(realmScope, session.communicator, 5.seconds)),
                CommunicatorRolloutMessenger(realmScope, session.communicator),
                AcceptedDeploymentContents(),
                projections,
                state,
                telemetry = telemetry,
                coverage = engineCoverage,
                present = presentServices,
            ).run()
        }

        /** Resolves deployment content from this Realm host's accepted candidates and its assignment. */
        private inner class AcceptedDeploymentContents : DeploymentContents {
            override suspend fun newest(selection: RealmDeploymentSelection): ResolutionResult.Resolved? =
                telemetry.artifactSpan(
                    "artifact.deployment.resolve",
                    "artifact-deployment-resolve-failed",
                ) { span ->
                    span?.annotate {
                        attribute("realm.id", assignment.realmId.value)
                        attribute("service.id", serviceId.value)
                    }
                    resolveDeployment(
                        CandidateIndex(candidates.candidates()),
                        selection,
                        requireNotNull(assignment.primaryEngine),
                        requireNotNull(assignment.intent),
                    ) as? ResolutionResult.Resolved
                }

            override suspend fun manifests(content: DeploymentContent): Map<ArtifactId, ImprintManifest>? =
                CandidateIndex(candidates.candidates()).manifestsOf(content)
        }

        private fun HostedMessagingSession.realmScope() =
            RealmRouteScope(organizationId = organizationId, realmId = assignment.realmId.value)

        override suspend fun close() {
            maintenance?.cancelAndJoin()
            engineFollower.cancelAndJoin()
            serverFollower.cancelAndJoin()
            coordinator?.cancelAndJoin()
            coordinator = null
            router?.stop()?.requireSuccess("stop")
            router = null
            runtimeHosts.follow(null)
            participant.close()
        }

        private suspend fun maintainArtifacts() {
            telemetry.artifactSpan(
                "artifact.maintenance",
                "artifact-maintenance-failed",
            ) { span ->
                val current = rolloutState?.committed()
                val previous = rolloutState?.previous()
                val shared = ownSharedArtifacts.catalog()
                val accepted = candidates.candidates()
                val projectionDigests =
                    buildSet {
                        current?.projections?.values?.mapTo(this) { it.reference.blob.toApi() }
                        previous?.projections?.values?.mapTo(this) { it.reference.blob.toApi() }
                    }
                val protection =
                    DigestProtectionState(
                        currentDeployment = current?.snapshot,
                        previousDeployment = previous?.snapshot,
                        currentSharedArtifacts = shared.artifacts,
                        acceptedCandidateDigests = accepted.mapTo(mutableSetOf()) { it.artifact.digest },
                        rolloutProjectionDigests = projectionDigests,
                    )
                val deleted = localBlobs.collectGarbage(protection.protectedDigests())
                span?.annotate {
                    attribute("realm.id", assignment.realmId.value)
                    attribute("service.id", serviceId.value)
                    attribute("maintenance.deleted_count", deleted.toLong())
                }
            }
        }
    }
}

internal fun RegistrarState.invalidatesHostedMessagingSession(): Boolean =
    this is RegistrarState.DegradedAfterReady || this is RegistrarState.Failed || this is RegistrarState.Stopped

/** Derives artifact selection, with each host's enabled plugins, from unambiguous responding hosts without inferring absent assignments. */
internal fun List<RealmHostPresence>.deploymentSelectionOrNull(): RealmDeploymentSelection? {
    val responsesByService = groupBy { ServiceId(it.serviceId) }
    if (responsesByService.values.any { it.size != 1 }) return null
    val bases = responsesByService.mapValues { it.value.single().basis }
    val realmHosts = bases.filterValues { RuntimePlacement.REALM in it.roles }.keys
    if (realmHosts.size != 1) return null
    return RealmDeploymentSelection(
        realmService = realmHosts.single(),
        primaryEngineServices = bases.filterValues { RuntimePlacement.PRIMARY_ENGINE in it.roles }.keys.toCollection(linkedSetOf()),
        serviceApis = bases.mapValues { it.value.hostApi },
        pluginsByService = bases.mapValues { it.value.plugins.sortedBy(EnabledPlugin::name) }.filterValues { it.isNotEmpty() },
    )
}

private fun <Value> RegistrarResult<Value>.requireSuccess(): Value =
    when (this) {
        is RegistrarResult.Success -> value
        is RegistrarResult.Failure -> error("Loader service is unavailable: $failure")
    }

private fun com.typewritermc.services.libs.registrar.RegistrarStopResult.requireSuccess() {
    if (this is com.typewritermc.services.libs.registrar.RegistrarStopResult.Failure) {
        error("Loader service stop failed: $failures")
    }
}

private fun RouterResult.requireSuccess(operation: String) {
    if (this is RouterResult.Failure) error("Artifact host router $operation failed: $error")
}
