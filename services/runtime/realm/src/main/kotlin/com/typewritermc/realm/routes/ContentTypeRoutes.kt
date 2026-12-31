package com.typewritermc.realm.routes

import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.contentTypes
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.contentTypeMeanings
import com.typewritermc.realm.operation.OperationCatalogChanged
import com.typewritermc.realm.operation.StaleOperationObservation
import com.typewritermc.realm.operation.observeDraft
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutesBuilder
import com.typewritermc.types.requireValid
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.content_types.ResolveContentTypesRequest
import skirout.editor.v1.content_types.ResolveContentTypesResponse

/**
 * Answers what the types mean that resources compute or declare, from the caller's working observation. It answers for a
 * draft that a save would refuse too, since the editor needs the type to offer a value that fits.
 */
internal class ContentTypeRoutes(
    private val views: AuthoringViewStore,
    private val address: RealmRouteScope,
) {
    fun register(builder: CommunicatorRoutesBuilder) =
        with(builder) {
            unary(address.contentTypes) { call -> resolve(call.request) }
        }

    internal fun resolve(request: ResolveContentTypesRequest): ResolveContentTypesResponse =
        try {
            request.resources.forEach { it.requireValid() }
            val types =
                views.observeDraft(request.generation, request.context.decodeWorkingContext()) { view ->
                    require(request.resources.all { it in view.resources }) { "One of these resources does not exist." }
                    view.read { reads -> with(reads) { contentTypeMeanings(request.resources) } }
                }
            ResolveContentTypesResponse.createResolved(types = types)
        } catch (stale: StaleOperationObservation) {
            ResolveContentTypesResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (changed: OperationCatalogChanged) {
            ResolveContentTypesResponse.createCatalogChangedError(actualGeneration = changed.actual)
        } catch (invalid: IllegalArgumentException) {
            ResolveContentTypesResponse.createInvalidError(diagnostics = listOf(invalid.diagnostic("invalid_resolve")))
        }
}
