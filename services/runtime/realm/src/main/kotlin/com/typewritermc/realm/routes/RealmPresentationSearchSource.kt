package com.typewritermc.realm.routes

import com.typewritermc.capability.RealmCapabilityPermissionDeniedException
import com.typewritermc.capability.RealmCapabilityRegistry
import com.typewritermc.capability.RealmCapabilityRuntime
import com.typewritermc.capability.RealmSearchContext
import com.typewritermc.capability.RealmSearchUpdate
import com.typewritermc.capability.ResourceOperationSearchContext
import com.typewritermc.operations.OperationInvocation
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.operation.StaleOperationObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.types.isValid
import com.typewritermc.types.payload
import com.typewritermc.types.requirePortable
import com.typewritermc.types.toSkir
import com.typewritermc.types.toTemplate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.transformWhile
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.capability.CapabilityDefinition
import skirout.editor.v1.resource_operations.StaleAuthoringObservation
import skirout.editor.v1.search.RealmPresentationSearchRequest
import skirout.editor.v1.search.RealmPresentationSearchStatus
import skirout.editor.v1.search.RealmPresentationSearchUpdate
import skirout.editor.v1.type_catalog.DataValue

interface RealmPresentationSearchSource {
    suspend fun watch(
        id: PresentationSearchId,
        request: RealmPresentationSearchRequest,
        updates: RealmPresentationSearchUpdatePublisher,
    ): RealmPresentationSearchUpdate

    fun cancel(id: PresentationSearchId): Boolean
}

fun interface RealmPresentationSearchUpdatePublisher {
    suspend fun publish(update: RealmPresentationSearchUpdate)
}

class UnavailableRealmPresentationSearchSource : RealmPresentationSearchSource {
    override suspend fun watch(
        id: PresentationSearchId,
        request: RealmPresentationSearchRequest,
        updates: RealmPresentationSearchUpdatePublisher,
    ): RealmPresentationSearchUpdate = unavailableRealmPresentationSearchUpdate(request.subscriptionId)

    override fun cancel(id: PresentationSearchId): Boolean = false
}

/**
 * Answers presentation searches from the capability a request names.
 *
 * Starting a search under an identity retires the previous one there. Every value a provider finds is published once,
 * and explicit completion marks the search ready and ends it. A search made for an operation selection also retains the
 * caller's working baseline and checks its saved observation before publishing updates. [PresentationSearchSubscriptions]
 * owns every running search, so explicit cancellation and the supplied scope bound its lifetime; the unary startup
 * response does not own the continuing search.
 */
class CapabilityRealmPresentationSearchSource(
    scope: CoroutineScope,
    private val catalogs: RealmCatalogStore,
    private val views: AuthoringViewStore,
) : RealmPresentationSearchSource {
    private val subscriptions = PresentationSearchSubscriptions(scope)

    override suspend fun watch(
        id: PresentationSearchId,
        request: RealmPresentationSearchRequest,
        updates: RealmPresentationSearchUpdatePublisher,
    ): RealmPresentationSearchUpdate = subscriptions.open(id, request.subscriptionId, updates) { search(request, this) }

    override fun cancel(id: PresentationSearchId): Boolean = subscriptions.cancel(id)

    private suspend fun search(
        request: RealmPresentationSearchRequest,
        subscription: PresentationSearchSubscription,
    ) {
        val current =
            catalogs.captureCurrentOrNull()
                ?: return subscription.refuse(
                    unavailableRealmPresentationSearchUpdate(request.subscriptionId, "Realm catalog is unavailable"),
                )
        current.use { catalog ->
            validate(request, catalog)?.let { return subscription.refuse(it) }
            val captured =
                try {
                    captureOperation(request)
                } catch (failure: Exception) {
                    return subscription.refuse(searchFailure(request.subscriptionId, failure, "Operation search context is invalid"))
                }
            captured.use { operation ->
                subscription.accept()
                subscription.conclude("Realm presentation search failed") { results(request, catalog, operation, subscription) }
            }
        }
    }

    /**
     * Publishes what the provider finds as it finds it, and returns the ending once the provider completed.
     *
     * Completing stops the provider, and the result is only returned after it stopped, so nothing it still does can follow
     * the end of the search. A provider that returns without completing may have missed rows, which is a failure. A batch
     * that changes nothing is no progress, so it is not published.
     */
    private suspend fun results(
        request: RealmPresentationSearchRequest,
        catalog: RealmCatalogLease,
        operation: CapturedOperationSearch?,
        subscription: PresentationSearchSubscription,
    ): RealmPresentationSearchUpdate {
        var guidance = emptyList<String>()
        var completed = false
        RealmCapabilityRegistry(catalog.capabilities)
            .requireSearch(request.capabilityId)
            .invoke(
                SearchContext(request.subscriptionId, operation?.context),
                RealmCapabilityRuntime(catalog.checked, catalog.nativeBindings),
                request.payload.requirePortable(),
                request.query,
            ).updates
            .transformWhile { update ->
                when (update) {
                    is RealmSearchUpdate.Partial -> emit(update)
                    RealmSearchUpdate.Complete -> completed = true
                }
                !completed
            }.collect { partial ->
                operation?.requireCurrent()
                if (partial.values.isEmpty() && partial.guidance == guidance) return@collect
                guidance = partial.guidance
                val found = partial.values.map { value -> value.requirePortable() }
                subscription.publish(searchSnapshot(request.subscriptionId, RealmPresentationSearchStatus.LOADING, found, guidance))
            }
        check(completed) { "Realm search ended before it was complete" }
        operation?.requireCurrent()
        return searchSnapshot(request.subscriptionId, RealmPresentationSearchStatus.READY, emptyList())
    }

    private fun captureOperation(request: RealmPresentationSearchRequest): CapturedOperationSearch? {
        val context = request.operationContext ?: return null
        val lease = views.capture()
        try {
            require(
                context.inputRevision >= 0 && request.generation == context.invocation.catalog &&
                    request.generation.value == lease.root.catalog.generation.value,
            )
            val invocation = context.invocation.decodeInvocation()
            val captured = context.context.decodeWorkingContext()
            val baseline = lease.operationObservation(captured)
            require(invocation.targets.all { it.toSkir() in baseline.resources }) { "The operation search selection changed." }
            require(invocation.origin.occurrences.all { baseline.links[it.id] == it }) { "The operation search origin changed." }
            return CapturedOperationSearch(
                lease,
                invocation,
                CapturedAuthoringReads(baseline),
                captured.confirmed,
                views,
            )
        } catch (failure: Throwable) {
            lease.close()
            throw failure
        }
    }

    private fun validate(
        request: RealmPresentationSearchRequest,
        catalog: RealmCatalogLease,
    ): RealmPresentationSearchUpdate? {
        if (request.generation.value != catalog.generation.value) {
            return searchError(request.subscriptionId, "Realm catalog generation is stale")
        }
        val descriptor =
            RealmCapabilityRegistry(catalog.capabilities)
                .definitions
                .filterIsInstance<CapabilityDefinition.SearchWrapper>()
                .map { it.value }
                .singleOrNull { it.capabilityId == request.capabilityId }
                ?: return searchError(request.subscriptionId, "Realm search capability is unavailable")
        val resultType =
            request.resultType.takeIf { it.isValid }
                ?: return searchError(request.subscriptionId, "Realm search result type is invalid")
        if (resultType != descriptor.resultType.toTemplate()) {
            return searchError(request.subscriptionId, "Realm search result type does not match its capability")
        }
        return null
    }
}

private data class SearchContext(
    override val invocationId: String,
    override val operationContext: ResourceOperationSearchContext? = null,
) : RealmSearchContext

private data class CapturedOperationSearch(
    val lease: AuthoringLease,
    val invocation: OperationInvocation,
    val reads: CapturedAuthoringReads,
    val observation: String,
    val views: AuthoringViewStore,
) : AutoCloseable by lease {
    val context get() = ResourceOperationSearchContext(invocation, reads)

    fun requireCurrent() {
        val health = reads.health()
        check(health.failures.isEmpty() && health.incomplete.isEmpty()) { "Operation search reads did not produce complete evidence" }
        val actual = views.read { it.observationId }
        if (actual != observation) throw StaleOperationObservation(actual)
    }
}

internal fun searchSnapshot(
    subscriptionId: String,
    status: RealmPresentationSearchStatus,
    values: List<DataValue>,
    guidance: List<String> = emptyList(),
): RealmPresentationSearchUpdate =
    RealmPresentationSearchUpdate.createSnapshot(
        subscriptionId = subscriptionId,
        status = status,
        values = values,
        guidance = guidance,
        diagnostics = emptyList(),
    )

private fun searchError(
    subscriptionId: String,
    message: String,
): RealmPresentationSearchUpdate =
    RealmPresentationSearchUpdate.createSnapshot(
        subscriptionId = subscriptionId,
        status = RealmPresentationSearchStatus.SEARCH_FAILED_ERROR,
        values = emptyList(),
        guidance = emptyList(),
        diagnostics = listOf(realmDiagnostic(message)),
    )

/**
 * The update that tells the panel why a search failed: its saved resources changed, its provider denied permission, or
 * [failure]'s own reason or [fallback].
 */
internal fun searchFailure(
    subscriptionId: String,
    failure: Throwable,
    fallback: String,
): RealmPresentationSearchUpdate =
    when (failure) {
        is StaleOperationObservation -> staleSearch(subscriptionId, failure.actual)
        is RealmCapabilityPermissionDeniedException -> deniedSearch(subscriptionId, failure.message ?: fallback)
        else -> unavailableRealmPresentationSearchUpdate(subscriptionId, failure.message ?: fallback)
    }

private fun deniedSearch(
    subscriptionId: String,
    message: String,
) = RealmPresentationSearchUpdate.createPermissionDeniedError(
    subscriptionId = subscriptionId,
    diagnostics = listOf(realmDiagnostic(message)),
)

private fun staleSearch(
    subscriptionId: String,
    actual: String,
) = RealmPresentationSearchUpdate.createStaleObservationError(
    subscriptionId = subscriptionId,
    observation = StaleAuthoringObservation(actual = AuthoringObservationId(value = actual)),
)

internal fun unavailableRealmPresentationSearchUpdate(
    subscriptionId: String,
    message: String = "Realm presentation search source is unavailable",
): RealmPresentationSearchUpdate =
    RealmPresentationSearchUpdate.createUnavailableError(
        subscriptionId = subscriptionId,
        diagnostics = listOf(realmDiagnostic(message)),
    )
