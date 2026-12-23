package com.typewritermc.realm.routes

import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.TRANSPORT_LIMITS
import com.typewritermc.protocol.transport.generated.editorPresentationSearch
import com.typewritermc.protocol.transport.generated.editorPresentationSearchCancel
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutesBuilder
import skirout.editor.v1.search.CancelRealmPresentationSearchResult
import skirout.editor.v1.search.RealmPresentationSearchStep
import skirout.editor.v1.search.RealmPresentationSearchUpdate

/**
 * Registers search startup, update publication, and explicit cancellation.
 *
 * It validates request shape and verifies subscription identity on both initial and later responses. Publication
 * failure is surfaced to the producer rather than silently reported as successful delivery.
 */
internal class RealmPresentationSearchRoutes(
    private val source: RealmPresentationSearchSource,
    private val realmAddress: RealmRouteScope,
) {
    /**
     * Registers search startup and cancellation on the current Realm router.
     *
     * Every update goes to the address its request came from, which only the panel that asked listens on, as a
     * numbered step. The transport frames replies but not updates, so a step whose encoding exceeds one message is
     * refused with [SearchUpdateTooLarge] before it takes a number. A step the transport refuses keeps its number, so
     * the panel notices it is missing. A source that returns a mismatched identity is converted to an error snapshot,
     * preventing one search from contaminating another.
     */
    fun register(builder: CommunicatorRoutesBuilder) =
        with(builder) {
            unary(realmAddress.editorPresentationSearchCancel) { call ->
                if (source.cancel(PresentationSearchId(call.address.scope.userId, call.address.search))) {
                    CancelRealmPresentationSearchResult.CANCELED
                } else {
                    CancelRealmPresentationSearchResult.NOT_FOUND_ERROR
                }
            }
            watch(realmAddress.editorPresentationSearch) { call ->
                invalidRealmPresentationSearchRequest(call.request)?.let { return@watch it }

                val codec = call.contract.updates.codec
                var sequence = 0
                val response =
                    source.watch(PresentationSearchId(call.address.scope.userId, call.address.search), call.request) { update ->
                        val step =
                            RealmPresentationSearchStep(
                                sequence = sequence + 1,
                                update = update.forSubscription(call.request.subscriptionId),
                            )
                        if (codec.encode(step).size > TRANSPORT_LIMITS.chunkBytes) throw SearchUpdateTooLarge()
                        sequence = step.sequence
                        call.communicator.publishUpdate(call.contract, call.address, step).requirePublished()
                    }
                response.forSubscription(call.request.subscriptionId)
            }
        }
}

private fun RealmPresentationSearchUpdate.forSubscription(subscriptionId: String): RealmPresentationSearchUpdate {
    val actualSubscriptionId =
        when (this) {
            is RealmPresentationSearchUpdate.SnapshotWrapper -> value.subscriptionId
            is RealmPresentationSearchUpdate.UnavailableErrorWrapper -> value.subscriptionId
            is RealmPresentationSearchUpdate.StaleObservationErrorWrapper -> value.subscriptionId
            is RealmPresentationSearchUpdate.PermissionDeniedErrorWrapper -> value.subscriptionId
            else -> null
        }
    if (actualSubscriptionId == subscriptionId) return this

    return invalidRealmPresentationSearchResponse(subscriptionId)
}
