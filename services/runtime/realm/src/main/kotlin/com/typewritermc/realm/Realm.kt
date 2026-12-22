package com.typewritermc.realm

import com.surrealdb.Surreal
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.RuntimeCleanupOwner
import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.failures.rethrowExceptional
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
import com.typewritermc.realm.edit.AuthoringRepository
import com.typewritermc.realm.edit.EditAttempt
import com.typewritermc.realm.edit.RealmAuthoringOwner
import com.typewritermc.realm.edit.RealmStructureProvisioning
import com.typewritermc.realm.edit.SurrealAuthoringStorage
import com.typewritermc.realm.operation.PreparationCoordinator
import com.typewritermc.realm.operation.PreparationEvaluator
import com.typewritermc.realm.publication.AuthoringAcceptance
import com.typewritermc.realm.publication.CompiledArtifactProducerRegistry
import com.typewritermc.realm.publication.CompiledRootStatuses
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
import com.typewritermc.realm.session.RealmSessionsBucket
import com.typewritermc.realm.session.SessionAdmissions
import com.typewritermc.realm.storage.RealmDatabaseProvider
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.realm.storage.StoredRuleRuntime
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
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.kernel.v1.principal_id.PrincipalId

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
    private val catalogInvalidations = RealmCatalogInvalidationProcess(catalogs, scope, telemetry, retryPolicy, delayScheduler)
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
    private var sessionsBucket: Job? = null
    private var coverageFollower: Job? = null
    private var storedRuntime: StoredRuleRuntime? = null
    private var storedWorkers: List<Job> = emptyList()

    context(main: MainSpanScope)
    suspend fun start(realmId: String) {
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
            val authoring = RealmAuthoringOwner(storage, viewStore, findings = { checks?.findings().orEmpty() }, telemetry = telemetry)
            catalogs.captureCurrent().use { next ->
                catalogActivator.activate(authoring, next)
            }
            val checkRuntime = RealmCheckRuntime(viewStore, telemetry)
            checks = checkRuntime
            val compiledContent = SurrealRegisteredCompiledContentRepository(connected)
            val compilation = CompiledArtifactProducerRegistry(listOf(ResourceGraphArtifactProducer))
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
                    findings = checkRuntime::findings,
                )
            this.publication = publisher
            val editorUpdates = EditorUpdatePublisher(viewStore, publisher, checkRuntime.findingChanges, telemetry, scope)
            this.editorUpdates = editorUpdates
            checkRuntime.start()
            val routedAuthoring = HintingAuthoringRepository(authoring, editorUpdates)
            RealmStructureProvisioning(routedAuthoring, realmId).ensure(viewStore)
            publisher.recoverInterrupted()
            publisher.start(scope, viewStore.changes)
            val preparation =
                PreparationCoordinator(
                    catalog = catalogs::captureCurrent,
                    evaluator = preparationEvaluator,
                )
            val activeRegistrarScope = RealmRuntimeScope(scope, facts)
            registrarScope = activeRegistrarScope
            with(activeRegistrarScope) {
                registrars.forEach { registrar -> registrar.register() }
            }
            val execution =
                com.typewritermc.realm.publication
                    .PublishedExecution(compiledContent, host.sharedArtifacts)
            val stored = StoredRepository(connected)
            val storedRules = catalogs.captureCurrent().use { StoredRuleRuntime(stored, it, published = execution::load) }
            storedRuntime = storedRules
            storedWorkers = maintainStored(stored, storedRules)
            routeFactory =
                RealmRouteFactory(
                    stored = { address, communicator ->
                        StoredRoutes(stored, address, communicator, scope) { call, now ->
                            catalogs.captureCurrent().use { lease ->
                                val values = execution.load(publication, lease)
                                execute(StoredCodec(values.catalog, values.bindings), call, now, execution = values)
                            }
                        }
                    },
                    authoring = routedAuthoring,
                    views = viewStore,
                    checks = checkRuntime,
                    compiledContent = compiledContent,
                    compiledRootStatuses = CompiledRootStatuses(compilation, compiledContent),
                    publisher = publisher,
                    editorCatalog = RetainedRealmEditorCatalogSource(catalogs),
                    preparation = preparation,
                    presentationSearch = CapabilityRealmPresentationSearchSource(scope, catalogs, viewStore),
                    capabilityInvocations = RealmCapabilityInvocationSource(catalogs),
                    editorUpdates = editorUpdates,
                )
            // Which entry types no engine runs comes from the deployment, and the view holds it under admission.
            coverageFollower = scope.launch { host.engineCoverage.collect { authoring.cover(it) } }
            val admissions =
                SessionAdmissions(stored) { player ->
                    catalogs.captureCurrent().use { lease -> StoredCodec(lease.checked, lease.nativeBindings).encode(player).ownerKey() }
                }
            val bucket = RealmSessionsBucket(realmId, telemetry, retryPolicy, admissions)
            sessionsBucket = scope.launch { host.messaging.collectLatest { session -> session?.let { bucket.ensure(it) } } }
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
                    if (current == null || !storedRules.step()) delay(20)
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (failure: Exception) {
                    telemetry.mainSpan(
                        "realm.stored.maintenance.failed",
                        ErrorSlug.of("realm-stored-maintenance-failed"),
                    ) { span ->
                        span.annotate { operationOutcome("failed") }
                        span.event(
                            "stored.maintenance.failed",
                            EventProjection.log(LogSeverity.WARN, "Stored computation failed"),
                        ) { exception(failure) }
                    }
                    delay(100)
                }
            }
        }
    }

    suspend fun shutdown() {
        if (database == null && router == null && serviceMonitor == null && sessionsBucket == null && coverageFollower == null) return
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
            storedWorkers.forEach { worker -> attempt { worker.cancelAndJoin() } }
            storedWorkers = emptyList()
            attempt { storedRuntime?.close() }
            storedRuntime = null
            attempt { serviceMonitor?.cancelAndJoin() }
            serviceMonitor = null
            attempt { sessionsBucket?.cancelAndJoin() }
            sessionsBucket = null
            attempt { coverageFollower?.cancelAndJoin() }
            coverageFollower = null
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
            attempt { publication?.close() }
            publication = null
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

/** Sends editors a change hint after every committed edit. Checks rerun on their own, from the view store. */
private class HintingAuthoringRepository(
    private val delegate: AuthoringRepository,
    private val events: EditorUpdatePublisher,
) : AuthoringRepository {
    override val window: AdmissionWindow get() = delegate.window

    override suspend fun commit(
        edit: PreparedEdit,
        attempt: EditAttempt,
    ): CommitPreparedEditResponse =
        delegate.commit(edit, attempt).also { result ->
            if (result is CommitPreparedEditResponse.CommittedWrapper) events.committed()
        }

    override suspend fun undo(
        commit: AuthoringCommitId,
        attempt: EditAttempt,
    ): UndoAuthoringCommitResponse =
        delegate.undo(commit, attempt).also { result ->
            if (result is UndoAuthoringCommitResponse.CommittedWrapper) events.committed()
        }

    override suspend fun submission(
        caller: PrincipalId,
        key: SubmissionKey,
        window: AdmissionWindow,
    ): QueryAuthoringSubmissionResponse = delegate.submission(caller, key, window)

    override suspend fun history(
        before: Long?,
        limit: Int,
    ): List<AuthoringCommit> = delegate.history(before, limit)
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
