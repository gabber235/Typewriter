package com.typewritermc.loader.rollout.testing

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactKind
import com.typewritermc.imprint.ArtifactRequirement
import com.typewritermc.imprint.CapabilityExtensionSourcePart
import com.typewritermc.imprint.CommonExtensionSourcePart
import com.typewritermc.imprint.EngineExtensionSourcePart
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.IMPRINT_MANIFEST_PATH
import com.typewritermc.imprint.ImprintManifest
import com.typewritermc.imprint.ImprintManifestCodec
import com.typewritermc.imprint.PluginRequirement
import com.typewritermc.imprint.RealmManifest
import com.typewritermc.imprint.ResolvedArtifact
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.api.EngineCoverage
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.RuntimeHealth
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import com.typewritermc.loader.api.StagedHostedRuntime
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.artifact.DeploymentArtifact
import com.typewritermc.loader.artifact.FileDigestBlobStore
import com.typewritermc.loader.deployment.DeploymentContent
import com.typewritermc.loader.deployment.DeploymentContentCodec
import com.typewritermc.loader.deployment.DeploymentGeneration
import com.typewritermc.loader.deployment.DeploymentSnapshot
import com.typewritermc.loader.deployment.RealmDeploymentSelection
import com.typewritermc.loader.deployment.ResolutionResult
import com.typewritermc.loader.deployment.engineCoverage
import com.typewritermc.loader.rollout.ArtifactHostAssignment
import com.typewritermc.loader.rollout.AssignmentPlace
import com.typewritermc.loader.rollout.BlobProjectionRepository
import com.typewritermc.loader.rollout.DeploymentContents
import com.typewritermc.loader.rollout.FileRolloutStateRepository
import com.typewritermc.loader.rollout.HostRolloutParticipant
import com.typewritermc.loader.rollout.ParticipantListener
import com.typewritermc.loader.rollout.PresenceProbe
import com.typewritermc.loader.rollout.ProbedRealmMembership
import com.typewritermc.loader.rollout.ProjectionSource
import com.typewritermc.loader.rollout.ProjectionStager
import com.typewritermc.loader.rollout.RealmId
import com.typewritermc.loader.rollout.RealmRollout
import com.typewritermc.loader.rollout.RolloutMessenger
import com.typewritermc.loader.rollout.RolloutTimings
import com.typewritermc.loader.rollout.VerifiedArtifactSource
import com.typewritermc.loader.rollout.commandKind
import com.typewritermc.loader.rollout.projectionOf
import com.typewritermc.loader.rollout.serviceIds
import com.typewritermc.loader.rollout.toSkir
import com.typewritermc.loader.runtime.HostedRuntimeStager
import com.typewritermc.loader.runtime.LoadedHostedRuntime
import com.typewritermc.loader.shared.FileSharedArtifactRepository
import com.typewritermc.loader.shared.SharedArtifactService
import com.typewritermc.loader.testing.FIXTURE_VERSION
import com.typewritermc.loader.testing.deploymentArtifact
import com.typewritermc.loader.testing.engineManifest
import com.typewritermc.loader.testing.perRuntime
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.InMemoryBlobEndpoint
import com.typewritermc.services.libs.registrar.ServiceId
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.api.common.AttributeKey
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import skirout.service.v1.rollout.ApplyRolloutCommandRequest
import skirout.service.v1.rollout.ApplyRolloutCommandResponse
import skirout.service.v1.rollout.ParticipantPhase
import skirout.service.v1.rollout.ParticipantStatus
import skirout.service.v1.rollout.ProjectionReference
import skirout.service.v1.rollout.QueryParticipantStatusRequest
import skirout.service.v1.rollout.RealmHostPresence
import skirout.service.v1.rollout.RolloutAttempt
import skirout.service.v1.rollout.RolloutCommandKind
import java.net.URL
import java.net.URLClassLoader
import java.nio.file.Files
import java.nio.file.Path
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

private val REALM = RealmId("realm")

/**
 * One host of a Realm: a real [HostRolloutParticipant] that the rollout reaches through messaging. The participant
 * stages fixture runtimes whose health and failures the test sets; [restart] replaces it with an empty one, as a new
 * process of the host does.
 */
class RealmHost internal constructor(
    val id: ServiceId,
    roles: Set<RuntimePlacement>,
    private val scope: CoroutineScope,
    private val projections: ProjectionSource,
    private val artifacts: VerifiedArtifactSource,
) {
    /** The roles the host announces in its presence. */
    var roles: Set<RuntimePlacement> = roles

    /** The host API the host announces in its presence. */
    var hostApi: String = FIXTURE_VERSION.value

    /** The Paper plugins the host reports enabled in its presence. */
    var plugins: List<EnabledPlugin> = emptyList()

    /** Every command that reached the host, in order. */
    val commands = mutableListOf<ApplyRolloutCommandRequest>()

    /** Every projection the host switched to running, in order; null when it went back to running nothing. */
    val switches = mutableListOf<ProjectionReference?>()

    /** What each runtime the host staged was given, in order. */
    val staged = mutableListOf<HostedDeploymentContext>()

    /** Whether the host answers at all; a host that left the Realm or lost its connection answers nothing. */
    var responding = true

    /** Decides per presence probe whether the host's answer arrives. */
    var answersProbe: () -> Boolean = { true }

    /** Decides per status query whether the host's reply arrives. */
    var answersStatus: (ParticipantStatus) -> Boolean = { true }

    /** How long a command takes to reach the participant. */
    var commandDuration: Duration = Duration.ZERO

    /** Whether staging a runtime fails, as a host that cannot load the candidate does. */
    var failsStaging = false

    /** Whether activating a staged runtime fails, as a host whose new projection does not start does. */
    var failsActivation = false

    /** The health every running runtime of the host reports. */
    var health: RuntimeHealth = RuntimeHealth.Healthy
        set(value) {
            field = value
            runtimes.forEach(FixtureRuntime::refresh)
        }

    private val root = Files.createTempDirectory("typewriter-host")
    private val inFlight = InFlightWork()
    private val hosted =
        object : HostedRuntimeHost {
            override val messaging: StateFlow<HostedMessagingSession?> = MutableStateFlow(null)
            override val openTelemetry: OpenTelemetry = OpenTelemetry.noop()
            override val work = inFlight.of(WorkRuntime("unstaged"))
            override val sharedArtifacts =
                SharedArtifactService(
                    REALM.value,
                    FileDigestBlobStore(root.resolve("blobs"), io = Dispatchers.IO),
                    FileSharedArtifactRepository(root.resolve("shared.cbor")),
                )
        }
    private var runtimes = mutableListOf<FixtureRuntime>()
    private var process = 0
    private var running: ProjectionReference? = null
    private var participant = start()

    val commandKinds: List<RolloutCommandKind> get() = commands.map { it.command.commandKind }

    /** The projection the host runs, or null while it runs nothing. */
    val runningProjection: ProjectionReference? get() = running

    /** The deployment generation of the projection the host runs, or null while it runs nothing. */
    val generation: Long? get() = running?.generation

    /** Whether the participant holds a staged projection, whether or not the host answers. */
    suspend fun isStaged(): Boolean = participant.status(ANY_ATTEMPT).phase is ParticipantPhase.StagedWrapper

    /** Starts a new process of the host: its participant holds nothing and its runtimes are gone. */
    fun restart() {
        participant = start()
    }

    internal fun presence(): RealmHostPresence? = if (responding && answersProbe()) presence(id, roles, hostApi, plugins) else null

    internal suspend fun status(attempt: RolloutAttempt): ParticipantStatus? =
        if (responding) participant.status(attempt).takeIf(answersStatus) else null

    internal suspend fun apply(
        request: ApplyRolloutCommandRequest,
        timeout: Duration,
    ): ApplyRolloutCommandResponse? {
        if (!responding) {
            delay(timeout)
            return null
        }
        commands += request
        delay(commandDuration)
        if (!responding) return null
        return participant.apply(request)
    }

    private fun start(): HostRolloutParticipant {
        val current = ++process
        running = null
        runtimes = mutableListOf()
        val place =
            AssignmentPlace(
                id,
                ArtifactHostAssignment(REALM, setOf(RuntimePlacement.PRIMARY_ENGINE), engineInstance = id.value),
                root.resolve("process-$current"),
            )
        val stager =
            HostedRuntimeStager { context ->
                check(!failsStaging) { "Staging failed." }
                staged += context
                val runtime = FixtureRuntime()
                runtimes += runtime
                LoadedHostedRuntime(runtime, URLClassLoader(emptyArray<URL>()))
            }
        val listener = ParticipantListener { status -> if (current == process) observed(status) }
        return HostRolloutParticipant(
            place,
            ProjectionStager(place, hosted.perRuntime(inFlight), projections, artifacts, stager),
            listener,
            scope,
        )
    }

    private fun observed(status: ParticipantStatus) {
        val now =
            when (val phase = status.phase) {
                is ParticipantPhase.ActiveWrapper -> phase.value.current.projection
                ParticipantPhase.IDLE -> null
                else -> return
            }
        if (now == running) return
        running = now
        switches += now
    }

    private inner class FixtureRuntime : StagedHostedRuntime {
        private val state = MutableStateFlow<RuntimeHealth>(RuntimeHealth.Staged)
        override val health: StateFlow<RuntimeHealth> = state
        private var live = false

        override suspend fun activate() {
            check(!failsActivation) { "Activation failed." }
            run()
        }

        override suspend fun quiesce() {
            live = false
        }

        override suspend fun resume() = run()

        override suspend fun close() {
            live = false
        }

        fun refresh() {
            if (live) state.value = this@RealmHost.health
        }

        private fun run() {
            live = true
            state.value = this@RealmHost.health
        }
    }

    private companion object {
        val ANY_ATTEMPT = RolloutAttempt(ordinal = 1, generation = 1)
    }
}

/**
 * The hosts of one Realm behind its presence probe and messenger, as the rollout reaches them: every responding host
 * answers presence and status, and a command reaches only the hosts it lists.
 */
private class FixtureRealm(
    private val hosts: List<RealmHost>,
) : PresenceProbe,
    RolloutMessenger {
    override suspend fun answering(): List<RealmHostPresence> = hosts.mapNotNull(RealmHost::presence)

    override suspend fun command(
        request: ApplyRolloutCommandRequest,
        timeout: Duration,
    ): List<ApplyRolloutCommandResponse> {
        val listed = hosts.filter { it.id.value in request.command.serviceIds }
        return coroutineScope { listed.map { async { it.apply(request, timeout) } }.awaitAll().filterNotNull() }
    }

    override suspend fun statuses(
        request: QueryParticipantStatusRequest,
        expected: Set<ServiceId>,
        timeout: Duration,
    ): Map<ServiceId, ParticipantStatus> = hosts.mapNotNull { host -> host.status(request.attempt)?.let { host.id to it } }.toMap()
}

/**
 * Accepted candidates that resolve to [content], whatever hosts the Realm has, until their artifacts are withdrawn:
 * a withdrawn content no longer resolves and has no manifests, as when a newer import of the same release replaced
 * one of its artifacts.
 */
class FixtureDeploymentContents(
    content: DeploymentContent = deploymentContent(),
    private val extensions: List<FixtureExtension> = emptyList(),
) : DeploymentContents {
    /** Every content this resolved to, so the artifact store can serve all of their artifacts. */
    internal val served = mutableListOf(content)
    private val withdrawn = mutableSetOf<DeploymentContent>()

    var content: DeploymentContent = content
        set(value) {
            field = value
            served += value
        }

    /** Stops accepting an artifact of [content]. */
    fun withdraw(content: DeploymentContent) {
        withdrawn += content
    }

    override suspend fun newest(selection: RealmDeploymentSelection) =
        content.takeUnless { it in withdrawn }?.let { ResolutionResult.Resolved(it, manifests) }

    override suspend fun manifests(content: DeploymentContent) = manifests.takeUnless { content in withdrawn }

    /** The manifest of every artifact this resolves to. */
    internal val manifests: Map<ArtifactId, ImprintManifest> get() = deploymentManifests(extensions)
}

/** Serves an archive holding the manifest of every artifact [contents] resolved to. */
private class FixtureArtifacts(
    private val root: Path,
    private val contents: FixtureDeploymentContents,
) : VerifiedArtifactSource {
    override suspend fun fetch(digest: ArtifactDigest): Path {
        val path = root.resolve(digest.value)
        if (Files.exists(path)) return path
        val artifact =
            contents.served
                .flatMap { listOf(it.realm, it.primaryEngine, it.panelEngine) + it.extensions }
                .first { it.digest == digest }
        Files.createDirectories(root)
        ZipOutputStream(Files.newOutputStream(path)).use { archive ->
            archive.putNextEntry(ZipEntry(IMPRINT_MANIFEST_PATH))
            archive.write(ImprintManifestCodec.encode(contents.manifests.getValue(artifact.coordinate.id)))
            archive.closeEntry()
        }
        return path
    }
}

/**
 * The rollout of Realm `realm` over the hosts added with [host], on the test's virtual clock, with production timings
 * and presence grace unless told otherwise. [start] runs it until the test ends.
 */
class RealmRolloutFixture(
    private val test: TestScope,
    private val timings: RolloutTimings = RolloutTimings(),
    private val presenceGrace: Duration = ProbedRealmMembership.DEFAULT_GRACE,
    extensions: List<FixtureExtension> = emptyList(),
) {
    private val root = Files.createTempDirectory("typewriter-rollout")
    private val clock = test.testScheduler.timeSource
    private val clockStart = clock.markNow()
    private val hosts = mutableListOf<RealmHost>()
    private val realm = FixtureRealm(hosts)
    private var running: Job? = null
    private val telemetry = TelemetryTestHarness.create()
    val state = FileRolloutStateRepository(REALM, root)
    val projections = BlobProjectionRepository(InMemoryBlobEndpoint())
    val contents = FixtureDeploymentContents(deploymentContent(extensions = extensions), extensions)

    /** What the rollout last reported the Realm's engines run, as the Realm's host hands it to the Realm. */
    val coverage = MutableStateFlow(EngineCoverage.UNKNOWN)

    /** The services whose hosts the rollout last found present. */
    val present = MutableStateFlow<Set<ServiceId>?>(null)
    private val artifacts = FixtureArtifacts(root.resolve("artifacts"), contents)

    /** How long the test has run on the virtual clock. */
    val elapsed: Duration get() = clockStart.elapsedNow()

    /** Adds a host with [roles] to the Realm. */
    fun host(
        id: String,
        roles: Set<RuntimePlacement> = RuntimePlacement.entries.toSet(),
    ): RealmHost = RealmHost(ServiceId(id), roles, test.backgroundScope, projections, artifacts).also(hosts::add)

    fun start() {
        val rollout =
            RealmRollout(
                REALM,
                ProbedRealmMembership(realm, presenceGrace, clock),
                realm,
                contents,
                projections,
                state,
                timings,
                telemetry.telemetry,
                clock,
                coverage,
                present,
            )
        running = test.backgroundScope.launch { rollout.run() }
    }

    /**
     * Restarts the process of [realmHost], which runs the rollout: the rollout starts over from the state it persisted
     * and the host's participant starts empty.
     */
    fun restartRealm(realmHost: RealmHost) {
        running?.cancel()
        realmHost.restart()
        start()
    }

    /**
     * Starts the rollout with [away] not answering and waits until the other hosts committed the first generation, so
     * [away] joins the committed deployment once it answers.
     */
    suspend fun startCommittedWithout(away: RealmHost) {
        away.responding = false
        start()
        checkNotNull(until(1.minutes) { committedGeneration() == 1L }) { "The hosts other than ${away.id.value} did not commit." }
    }

    /** The slug of every degraded outcome the rollout recorded, in order. */
    fun degradedSlugs(): List<String> =
        telemetry
            .finishedSpans()
            .flatMap { span -> span.events.filter { it.name == "exception.degraded" } }
            .mapNotNull { it.attributes.get(AttributeKey.stringKey("exception.slug")) }

    /** The generation the Realm committed last, or null before its first commit. */
    suspend fun committedGeneration(): Long? =
        state
            .committed()
            ?.snapshot
            ?.generation
            ?.value

    /** Whether [host] runs the projection the committed deployment recorded for it. */
    suspend fun runsCommitted(host: RealmHost): Boolean {
        val recorded =
            state
                .committed()
                ?.projections
                ?.get(host.id)
                ?.reference ?: return false
        return host.runningProjection == recorded
    }

    /**
     * Advances the virtual clock until [condition] holds and returns [elapsed] at that moment, or null when it did not
     * hold within [limit].
     */
    suspend fun until(
        limit: Duration,
        condition: suspend () -> Boolean,
    ): Duration? {
        val deadline = clock.markNow() + limit
        while (true) {
            test.runCurrent()
            if (condition()) return elapsed
            if (deadline.hasPassedNow()) return null
            test.advanceTimeBy(100.milliseconds)
        }
    }

    /**
     * What the projection [host] runs decided for source part [part] of the deployment's extension, or null while the
     * host runs nothing.
     */
    suspend fun partOn(
        host: RealmHost,
        part: String,
    ): SourcePartDisposition? =
        host.runningProjection
            ?.let { projections.fetch(it) }
            ?.extensions
            ?.single()
            ?.sourceParts
            ?.single { it.name == part }
            ?.disposition

    /** Advances the virtual clock by [duration]. */
    fun wait(duration: Duration) {
        test.advanceTimeBy(duration)
        test.runCurrent()
    }
}

private val realmArtifact = deploymentArtifact("typewritermc:realm", ArtifactKind.REALM, "realm")
private val panelArtifact = deploymentArtifact("typewritermc:panel", ArtifactKind.ENGINE, "panel")

/** Deployment content with a Realm, a panel engine, a primary engine built from [primary], and [extensions]. */
fun deploymentContent(
    primary: String = "paper",
    extensions: List<FixtureExtension> = emptyList(),
): DeploymentContent =
    DeploymentContent(
        realm = realmArtifact,
        primaryEngine = deploymentArtifact("typewritermc:paper", ArtifactKind.ENGINE, primary),
        panelEngine = panelArtifact,
        extensions = extensions.map(FixtureExtension::artifact),
    )

/** Generation one of [deploymentContent] with [extensions]. */
fun deploymentSnapshot(extensions: List<FixtureExtension> = emptyList()): DeploymentSnapshot {
    val content = deploymentContent(extensions = extensions)
    return DeploymentSnapshot(DeploymentGeneration(1), DeploymentContentCodec.digest(content), content)
}

/** The capability the primary engine of every [deploymentManifests] resolves and the panel engine lacks. */
val PRIMARY_ENGINE_CAPABILITY = ArtifactId("typewritermc:minecraft")

/** The manifests of every [deploymentContent] with [extensions]: its artifacts share identities and versions. */
fun deploymentManifests(extensions: List<FixtureExtension> = emptyList()): Map<ArtifactId, ImprintManifest> {
    val primary = deploymentContent().primaryEngine
    return extensions.associate { it.artifact.coordinate.id to it.manifest } +
        mapOf(
            realmArtifact.coordinate.id to
                RealmManifest(
                    id = realmArtifact.coordinate.id,
                    version = realmArtifact.coordinate.version,
                    hostApi = VersionConstraint("^1"),
                    runtimeEntrypointClass = "fixture.Runtime",
                    contributions = emptyList(),
                ),
            panelArtifact.coordinate.id to engineManifest(panelArtifact),
            primary.coordinate.id to engineManifest(primary, listOf(PRIMARY_ENGINE_CAPABILITY)),
        )
}

fun presence(
    host: ServiceId,
    roles: Set<RuntimePlacement>,
    hostApi: String = FIXTURE_VERSION.value,
    plugins: List<EnabledPlugin> = emptyList(),
) = RealmHostPresence(
    serviceId = host.value,
    hostApi = hostApi,
    assignedRoles = roles.map { it.toSkir() },
    plugins = plugins.map { it.toSkir() },
)

/** One extension of a fixture deployment: its artifact and its manifest. */
class FixtureExtension(
    val artifact: DeploymentArtifact,
    val manifest: ExtensionManifest,
)

/**
 * One source part of extension [integrations] for the engine [engine], or for any engine with [capability] when one is
 * given: the Paper plugins it uses and the entry types its handlers run, by canonical text.
 */
data class FixturePart(
    val name: String,
    val plugins: List<String> = emptyList(),
    val handles: List<String> = emptyList(),
    val engine: String = "typewritermc:paper",
    val capability: String? = null,
)

/** Extension `fixture:integrations` with a common part and one targeted part for each of [parts]. */
fun integrations(vararg parts: FixturePart): FixtureExtension {
    val id = ArtifactId("fixture:integrations")
    return FixtureExtension(
        deploymentArtifact(id.value, ArtifactKind.EXTENSION, "integrations"),
        ExtensionManifest(
            id = id,
            version = FIXTURE_VERSION,
            sourceParts =
                listOf(CommonExtensionSourcePart()) +
                    parts.map { part ->
                        val plugins = part.plugins.map(::PluginRequirement)
                        val handled = part.handles.map(::EntryTypeId)
                        if (part.capability != null) {
                            val capability = ResolvedArtifact(ArtifactId(part.capability), FIXTURE_VERSION, ArtifactKind.CAPABILITY)
                            CapabilityExtensionSourcePart(
                                name = part.name,
                                requirements = listOf(ArtifactRequirement(capability.id, VersionConstraint("^1"))),
                                resolved = listOf(capability),
                                plugins = plugins,
                                handledEntries = handled,
                            )
                        } else {
                            val engine = ResolvedArtifact(ArtifactId(part.engine), FIXTURE_VERSION, ArtifactKind.ENGINE)
                            EngineExtensionSourcePart(
                                name = part.name,
                                requirement = ArtifactRequirement(engine.id, VersionConstraint("^1")),
                                resolved = engine,
                                plugins = plugins,
                                handledEntries = handled,
                            )
                        }
                    },
            buildProvenance = emptyList(),
            contributions = emptyList(),
        ),
    )
}

fun ApplyRolloutCommandRequest.projectionFor(host: ServiceId): ProjectionReference = requireNotNull(command.projectionOf(host.value))

/**
 * Which entry types no engine runs in a deployment of extension [integrations] made of [parts], on a Realm of the
 * Realm's host and one primary engine host that reports [plugins].
 */
fun coverageOf(
    vararg parts: FixturePart,
    plugins: List<EnabledPlugin> = emptyList(),
): Map<EntryTypeId, List<String>> {
    val realm = ServiceId("realm-service")
    val paper = ServiceId("paper")
    val extension = integrations(*parts)
    val selection =
        RealmDeploymentSelection(
            realmService = realm,
            primaryEngineServices = setOf(paper),
            serviceApis = mapOf(realm to FIXTURE_VERSION, paper to FIXTURE_VERSION),
            pluginsByService = mapOf(paper to plugins),
        )
    return deploymentSnapshot(listOf(extension))
        .engineCoverage(selection, selection.selectedServices(), deploymentManifests(listOf(extension)))
        .unrun
}
