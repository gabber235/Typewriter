package com.typewritermc.engine.evidence

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.toSession
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.held
import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.evidence.Inspection
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.panelEngineIdOf
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.engineEvidence
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.evidence.EvidenceRefusal
import skirout.editor.v1.evidence.ReadEngineEvidenceRequest
import skirout.editor.v1.evidence.ReadEngineEvidenceResponse
import kotlin.time.Duration.Companion.seconds

/** The id of the realm's panel engine, which holds the session of every tab. */
fun panelEngineOf(realm: String): EngineId = EngineId(panelEngineIdOf(realm))

/**
 * Lets the realm's panel engine read the evidence of this one. The broker lets only the service that owns the realm ask.
 * That does not make the viewer true, so the tab must be a session the panel engine holds now, and this engine's own
 * parts decide what it may read.
 */
class EvidenceInbox(
    private val holding: Holding,
    private val inspections: EngineEvidence,
    private val graph: EngineGraph,
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
) : RuntimeRegistrar {
    private val panel = panelEngineOf(realm)

    /** Answers the panel engine until cancelled. */
    suspend fun serve(): Nothing =
        messaging.serveEach(PARALLELISM) { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes {
                unary(scope.engineEvidence(holding.engine.id.value), PARALLELISM) { call -> handle(call.request) }
            }
        }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    private suspend fun handle(request: ReadEngineEvidenceRequest): ReadEngineEvidenceResponse =
        when (request) {
            is ReadEngineEvidenceRequest.ReadWrapper -> {
                read(request.value)
            }

            is ReadEngineEvidenceRequest.CloseWrapper -> {
                inspections.close(Inspection(request.value))
                ReadEngineEvidenceResponse.CLOSED
            }

            else -> {
                refused(EvidenceRefusal.NOT_PERMITTED)
            }
        }

    private suspend fun read(request: ReadEngineEvidenceRequest.Read): ReadEngineEvidenceResponse {
        val viewer = runCatching { request.viewer.toSession() }.getOrNull()
        if (viewer == null || !isOpenTab(viewer)) return refused(EvidenceRefusal.UNKNOWN_TAB)
        val lane = request.lane.toLane() ?: return refused(EvidenceRefusal.NOT_PERMITTED)
        return when (val answer = inspections.readForPanel(viewer, lane, request.after, request.limit, request.grant)) {
            is InspectionAnswer.Page -> {
                ReadEngineEvidenceResponse.createPage(page = answer.page.toWire(), inspection = answer.inspection.id)
            }

            InspectionAnswer.NotPermitted -> {
                refused(EvidenceRefusal.NOT_PERMITTED)
            }

            InspectionAnswer.Saturated -> {
                refused(EvidenceRefusal.SATURATED)
            }
        }
    }

    /** Whether the panel engine holds [tab] now. What cannot be told in time is no open tab. */
    private suspend fun isOpenTab(tab: Session): Boolean {
        if (holding.engine.id == panel) return tab in holding.held
        // The caller waits for its answer and holds nothing of the game.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val holds = withTimeoutOrNull(HOLDER_WITHIN) { graph.await(HoldsOf(tab)) } ?: return false
        return holds.elsewhere[tab]?.holder == panel
    }

    private fun refused(refusal: EvidenceRefusal) = ReadEngineEvidenceResponse.RefusedErrorWrapper(refusal)

    private companion object {
        const val PARALLELISM = 16
        val HOLDER_WITHIN = 3.seconds
    }
}
