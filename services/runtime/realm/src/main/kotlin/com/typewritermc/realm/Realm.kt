package com.typewritermc.realm

import com.surrealdb.Surreal
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.RuntimeCleanupOwner
import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.identity.Identity
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.InMemoryAuthoringViewStore
import com.typewritermc.realm.authoring.RealmGraphTelemetry
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.checking.RealmCheckRuntime
import com.typewritermc.realm.checking.checkingServices
import com.typewritermc.realm.edit.FieldEditAuthority
import com.typewritermc.realm.edit.RealmAuthoringOwner
import com.typewritermc.realm.edit.RealmStructureProvisioning
import com.typewritermc.realm.edit.ServerKnowledgeFollower
import com.typewritermc.realm.edit.SurrealAuthoringStorage
import com.typewritermc.realm.operation.PreparationCoordinator
import com.typewritermc.realm.operation.PreparationEvaluator
import com.typewritermc.realm.publication.AuthoringAcceptance
import com.typewritermc.realm.publication.CompiledArtifactProducerRegistry
import com.typewritermc.realm.publication.CompiledRootStatuses
import com.typewritermc.realm.publication.DeadlineReview
import com.typewritermc.realm.publication.EngineImplementationSource
import com.typewritermc.realm.publication.RealmPublicationCoordinator
import com.typewritermc.realm.publication.RegisteredCompiledArtifactStore
import com.typewritermc.realm.publication.ResourceGraphArtifactProducer
import com.typewritermc.realm.publication.SurrealPublicationAttemptStore
import com.typewritermc.realm.publication.SurrealRegisteredCompiledContentRepository
import com.typewritermc.realm.routes.CapabilityRealmPresentationSearchSource
import com.typewritermc.realm.routes.EditorUpdatePublisher
import com.typewritermc.realm.routes.RealmCapabilityInvocationSource
import com.typewritermc.realm.routes.RealmCatalogInvalidationProcess
import com.typewritermc.realm.routes.RealmRouteFactory
import com.typewritermc.realm.routes.RetainedRealmEditorCatalogSource
import com.typewritermc.realm.routes.StoredRoutes
import com.typewritermc.realm.session.EngineAdmissions
import com.typewritermc.realm.session.EngineOwners
import com.typewritermc.realm.session.RealmBuckets
import com.typewritermc.realm.session.SessionAdmissions
import com.typewritermc.realm.storage.PublishedReader
import com.typewritermc.realm.storage.RealmDatabaseProvider
import com.typewritermc.realm.storage.Retries
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.realm.storage.StoredRuleRuntime
import com.typewritermc.realm.storage.StoredStep
import com.typewritermc.realm.storage.execute
import com.typewritermc.realm.storage.ownerKey
import com.typewritermc.services.libs.communicator.router.CommunicatorRouter
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.RouterState
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.EventProjection
import com.typewritermc.services.libs.telemetry.LogSeverity
import com.typewritermc.services.libs.telemetry.MainSpanScope
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.childSpan
import com.typewritermc.services.libs.telemetry.mainSpan
import com.typewritermc.services.libs.utils.DelayScheduler
import com.typewritermc.services.libs.utils.RetryPolicy
import com.typewritermc.services.libs.utils.closeAll
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * Owns the active Realm authoring services between activation and quiescence.
 *
 * Persistent resources are loaded into a retained [AuthoringViewStore]. The authoring repository admits edits,
 * checks evaluate captured inputs, and the publication coordinator compiles accepted saved views into shared
 * artifacts. Editor routes expose these services through the current host messaging session.
 *
 * Session replacement rebuilds routing while database, checks, and publication remain active. Shutdown retires
 * publishers and routes before closing their views and database. The managed runtime serializes activation
 * and shutdown; the local lifecycle mutex protects router replacement within an activation.
 *
 * The realm runtime is its composition root: it wires storage, catalogs, the host and the engine source into one deployment.
 */
@Suppress("LongParameterList")
internal class Realm(
    private val databaseProvider: RealmDatabaseProvider,
    private val catalogs: RealmCatalogStore,
    private val scope: CoroutineScope,
    private val telemetry: ServiceTelemetry,
    private val retryPolicy: RetryPolicy,
    private val delayScheduler: DelayScheduler,
    private val host: HostedRuntimeHost,
    private val registrars: List<RuntimeRegistrar>,
    private val facts: DeploymentFacts,
    private val preparationEvaluator: PreparationEvaluator,
    private val engine: EngineImplementationSource,
    private val catalogActivator: RealmCatalogActivator = DefaultRealmCatalogActivator,
) {
    private val lifecycle = Mutex()
    private val retries = Retries(telemetry, retryPolicy)
    private val catalogInvalidations = RealmCatalogInvalidationProcess(catalogs, scope, retries)
    private var database: Surreal? = null
    private var views: AuthoringViewStore? = null
    private var checks: RealmCheckRuntime? = null
    private var publication: RealmPublicationCoordinator? = null
    private var editorUpdates: EditorUpdatePublisher? = null
    private var registrarScope: RealmRuntimeScope? = null
    private var routeFactory: RealmRouteFactory? = null
    private var router: CommunicatorRouter? = null
    private var routerSession: Long? = null
    private var serviceMonitor: Job? = null
    private var buckets: Job? = null
    private var coverageFollower: Job? = null
    private var engineFollower: Job? = null
    private var serverFollower: Job? = null
    private var storedRuntime: StoredRuleRuntime? = null
    private var storedWorkers: List<Job> = emptyList()

    /** Starts the realm [realmId], which the service [hostService] runs. */
    context(main: MainSpanScope)
    suspend fun start(
        realmId: String,
        hostService: String,
    ) {
        check(database == null) { "Realm is already started" }
        val connected = childSpan("realm.database.initialize") { databaseProvider.connect() }
        try {
            database = connected
            val catalog = catalogs.captureCurrent()
            val storage = SurrealAuthoringStorage(connected)
            val seed = storage.readCoherent()
            val graphTelemetry = RealmGraphTelemetry(telemetry)
            val viewStore =
                InMemoryAuthoringViewStore(
                    catalog,
                    seed,
                    checkingServices(),
                    graphTelemetry,
                )
            views = viewStore
            val authoring =
                RealmAuthoringOwner(
                    storage,
                    viewStore,
                    findings = { checks?.findings().orEmpty() },
                    telemetry = telemetry,
                    committed = { commit -> editorUpdates?.committed(commit) },
                )
            catalogs.captureCurrent().use { next ->
                catalogActivator.activate(authoring, next)
            }
            val checkRuntime = RealmCheckRuntime(viewStore, telemetry)
            checks = checkRuntime
            val compiledContent = SurrealRegisteredCompiledContentRepository(connected)
            val compilation = CompiledArtifactProducerRegistry(listOf(ResourceGraphArtifactProducer))
            val stored = StoredRepository(connected)
            val execution =
                com.typewritermc.realm.publication
                    .PublishedExecution(compiledContent, host.sharedArtifacts)
            val publisher =
                RealmPublicationCoordinator(
                    acceptance = AuthoringAcceptance(viewStore, checkRuntime),
                    attempts = SurrealPublicationAttemptStore(connected),
                    artifacts =
                        RegisteredCompiledArtifactStore(
                            host.sharedArtifacts,
                            requireNotNull(host.publicationRetention) { "Realm needs publication retention" },
                        ),
                    engine = engine,
                    compilation = compilation,
                    results = compiledContent,
                    deadlines = DeadlineReview(stored, execution),
                    findings = checkRuntime::findings,
                )
            this.publication = publisher
            val editorUpdates = EditorUpdatePublisher(viewStore, publisher, checkRuntime.findingChanges, telemetry, scope)
            this.editorUpdates = editorUpdates
            checkRuntime.start()
            RealmStructureProvisioning(authoring, realmId).ensure(viewStore)
            publisher.recoverInterrupted()
            publisher.start(scope, viewStore.changes)
            val preparation =
                PreparationCoordinator(
                    capture = viewStore::capture,
                    evaluator = preparationEvaluator,
                )
            val activeRegistrarScope = RealmRuntimeScope(scope, facts)
            registrarScope = activeRegistrarScope
            with(activeRegistrarScope) {
                registrars.forEach { registrar -> registrar.register() }
            }
            val storedRules = catalogs.captureCurrent().use { StoredRuleRuntime(stored, it, published = execution::load) }
            storedRuntime = storedRules
            storedWorkers = maintainStored(stored, storedRules)
            val ownerOf = { identity: Identity ->
                catalogs.captureCurrent().use { lease -> StoredCodec(lease.checked, lease.nativeBindings).encode(identity).ownerKey() }
            }
            val engineOwners = EngineOwners({ host.attachedEngines.value }, ownerOf)
            routeFactory =
                RealmRouteFactory(
                    stored = { address, communicator ->
                        val published: PublishedReader = { read ->
                            catalogs.captureCurrent().use { lease ->
                                // An engine reports what its server has before anything is published.
                                val values = selected?.let { execution.load(it, lease) }
                                val codec =
                                    if (values == null) {
                                        StoredCodec(lease.checked, lease.nativeBindings)
                                    } else {
                                        StoredCodec(values.catalog, values.bindings)
                                    }
                                read(codec, values)
                            }
                        }
                        StoredRoutes(
                            stored,
                            address,
                            communicator,
                            scope,
                            engineOwners,
                            host.sharedArtifacts,
                            published,
                        ) { call, run, reporter ->
                            published { codec, values -> execute(codec, call, run, execution = values, reporter = reporter) }
                        }
                    },
                    authoring = authoring,
                    fieldEdits = { communicator -> FieldEditAuthority(hostService, { host.attachedEngines.value }, communicator) },
                    views = viewStore,
                    checks = checkRuntime,
                    compiledContent = compiledContent,
                    compiledRootStatuses = CompiledRootStatuses(compilation, compiledContent),
                    publisher = publisher,
                    editorCatalog = RetainedRealmEditorCatalogSource(catalogs),
                    preparation = preparation,
                    presentationSearch = CapabilityRealmPresentationSearchSource(scope, catalogs, viewStore),
                    capabilityInvocations = RealmCapabilityInvocationSource(catalogs, viewStore),
                    editorUpdates = editorUpdates,
                )
            // Which entry types no engine runs comes from the deployment, and the view holds it under admission.
            coverageFollower = scope.launch { host.engineCoverage.collect { authoring.cover(it) } }
            val engineAdmissions = EngineAdmissions(stored, retries, ownerOf)
            engineFollower = scope.launch(Dispatchers.IO) { engineAdmissions.follow(host.attachedEngines) }
            val knowledge = ServerKnowledgeFollower(host.gameServers, stored, viewStore, authoring, retries)
            serverFollower = scope.launch(Dispatchers.IO) { knowledge.follow() }
            val admissions = SessionAdmissions(stored, ownerOf)
            val creation = RealmBuckets(realmId, retries, admissions)
            buckets = scope.launch { host.messaging.collectLatest { session -> session?.let { creation.ensure(it) } } }
            val routesReady = CompletableDeferred<Unit>()
            serviceMonitor =
                scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    try {
                        host.messaging.collectLatest { session -> maintainRouter(realmId, session, routesReady) }
                    } catch (failure: Throwable) {
                        routesReady.completeExceptionally(failure)
                        throw failure
                    }
                }
            routesReady.await()
        } catch (failure: Throwable) {
            withContext(NonCancellable) { closeStartedResources(failure) }
            throw failure
        }
    }

    // A failing extension must leave its durable work available for the next turn.
    @Suppress("TooGenericExceptionCaught")
    private fun maintainStored(
        stored: StoredRepository,
        storedRules: StoredRuleRuntime,
    ) = List(2) {
        scope.launch(Dispatchers.IO) {
            var observed: String? = null
            while (isActive) {
                try {
                    val current = stored.publication()
                    if (current != null && current != observed) {
                        if (storedRules.install(current)) observed = current
                    }
                    val failures = mutableListOf<Pair<StoredStep, Exception>>()
                    val progressed = current != null && storedRules.step { step, failure -> failures += step to failure }
                    failures.forEach { (step, failure) -> maintenanceFailed(step.doing, failure) }
                    if (failures.isNotEmpty()) {
                        delay(100)
                    } else if (!progressed) {
                        delay(20)
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (failure: Exception) {
                    maintenanceFailed("taking over what is published", failure)
                    delay(100)
                }
            }
        }
    }

    private suspend fun maintenanceFailed(
        doing: String,
        failure: Exception,
    ) = telemetry.mainSpan(
        "realm.stored.maintenance.failed",
        ErrorSlug.of("realm-stored-maintenance-failed"),
    ) { span ->
        span.annotate { operationOutcome("failed") }
        span.event(
            "stored.maintenance.failed",
            EventProjection.log(LogSeverity.WARN, "Stored computation failed while $doing"),
        ) { exception(failure) }
    }

    suspend fun shutdown() {
        if (database == null && router == null && serviceMonitor == null && buckets == null && coverageFollower == null) return
        telemetry.mainSpan(
            name = "realm.routes.shutdown",
            unhandledFailureSlug = ErrorSlug.of("realm-routes-shutdown-failed"),
        ) {
            closeStartedResources()
            it.annotate { operationOutcome("completed") }
        }
    }

    /** Closes started resources in reverse dependency order, suppressing failures into [primary] when given. */
    private suspend fun closeStartedResources(primary: Throwable? = null) =
        closeAll(primary) {
            // A release can wait for the moment that an event is running, which these workers finish.
            attempt { publication?.close() }
            publication = null
            storedWorkers.forEach { worker -> attempt { worker.cancelAndJoin() } }
            storedWorkers = emptyList()
            attempt { storedRuntime?.close() }
            storedRuntime = null
            attempt { serviceMonitor?.cancelAndJoin() }
            serviceMonitor = null
            attempt { buckets?.cancelAndJoin() }
            buckets = null
            attempt { coverageFollower?.cancelAndJoin() }
            coverageFollower = null
            attempt { engineFollower?.cancelAndJoin() }
            engineFollower = null
            attempt { serverFollower?.cancelAndJoin() }
            serverFollower = null
            attempt { catalogInvalidations.stop() }
            attempt {
                lifecycle.withLock {
                    val active = router
                    router = null
                    routerSession = null
                    active?.closeIfNeeded("stop")
                }
            }
            attempt { routeFactory?.disconnect() }
            routeFactory = null
            attempt { checks?.close() }
            checks = null
            attempt { editorUpdates?.close() }
            editorUpdates = null
            attempt { registrarScope?.shutdown() }
            registrarScope = null
            attempt { views?.close() }
            views = null
            val activeDatabase = database
            database = null
            attempt { activeDatabase?.let { databaseProvider.close(it) } }
        }

    private suspend fun replaceRouter(
        realmId: String,
        session: HostedMessagingSession?,
    ): CommunicatorRouter? =
        lifecycle.withLock {
            val previous = router
            if (routerSession == session?.id && previous?.state == RouterState.RUNNING) return@withLock previous
            router = null
            routerSession = null
            previous?.closeIfNeeded("replace")
            routeFactory?.disconnect()
            editorUpdates?.unconfigure()
            if (session == null) {
                catalogInvalidations.stop()
                return@withLock null
            }
            val address = RealmRouteScope(realmId = realmId, organizationId = session.organizationId)
            val routes = checkNotNull(routeFactory) { "Realm routes are not initialized" }
            val replacement = session.communicator.createRouter(routes.create(address, session.communicator), scope)
            try {
                replacement.start().requireSuccess("start")
                catalogInvalidations.replaceCommunicator(session.communicator, address)
                router = replacement
                routerSession = session.id
                replacement
            } catch (failure: Throwable) {
                withContext(NonCancellable) {
                    runCatching { replacement.closeIfNeeded("failed replacement") }
                        .exceptionOrNull()
                        ?.let(failure::addSuppressed)
                }
                throw failure
            }
        }

    private suspend fun maintainRouter(
        realmId: String,
        session: HostedMessagingSession?,
        routesReady: CompletableDeferred<Unit>,
    ) {
        if (session == null) {
            replaceRouter(realmId, null)
            return
        }
        var retry = 0L
        while (host.messaging.value?.id == session.id) {
            try {
                telemetry.mainSpan(
                    name = "realm.routes.session",
                    unhandledFailureSlug = ErrorSlug.of("realm-routes-session-failed"),
                ) {
                    val active = checkNotNull(replaceRouter(realmId, session))
                    routesReady.complete(Unit)
                    active.stateFlow.first { state -> state == RouterState.STOPPED }
                    error("Realm router stopped while its messaging session remained active")
                }
            } catch (failure: Throwable) {
                failure.rethrowExceptional()
                if (host.messaging.value?.id != session.id) return
                delayScheduler.delay(retryPolicy.delayFor(retry++, 0.5))
            }
        }
    }
}

internal fun interface RealmCatalogActivator {
    suspend fun activate(
        repository: RealmAuthoringOwner,
        catalog: AuthoringCatalogLease,
    )
}

private object DefaultRealmCatalogActivator : RealmCatalogActivator {
    override suspend fun activate(
        repository: RealmAuthoringOwner,
        catalog: AuthoringCatalogLease,
    ) {
        repository.activateCatalog(catalog, install = {}, publish = {})
    }
}

private class RealmRuntimeScope(
    override val coroutineScope: CoroutineScope,
    override val facts: DeploymentFacts,
) : RuntimeScope {
    private val ownership = RuntimeCleanupOwner()

    override fun own(cleanup: suspend () -> Unit) = ownership.own(cleanup)

    override fun <R : AutoCloseable> own(resource: R): R = ownership.own(resource)

    suspend fun shutdown() = ownership.close()
}

private fun RouterResult.requireSuccess(operation: String) {
    if (this is RouterResult.Failure) error("Realm router $operation failed: $error")
}

private suspend fun CommunicatorRouter.closeIfNeeded(operation: String) {
    if (state == RouterState.STOPPED) return
    stop().requireSuccess(operation)
}
