package com.typewritermc.engine.panel

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.held
import com.typewritermc.engine.evidence.EngineEvidence
import com.typewritermc.engine.evidence.EvidenceAdvanced
import com.typewritermc.engine.evidence.EvidenceAdvancedKey
import com.typewritermc.engine.evidence.toLane
import com.typewritermc.engine.evidence.toWire
import com.typewritermc.engine.session.HoldersOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.Inspection
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.LiveKey
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.EngineEvidenceAddress
import com.typewritermc.protocol.transport.generated.engineEvidence
import com.typewritermc.protocol.transport.generated.evidenceRead
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.evidence.EvidencePage
import skirout.editor.v1.evidence.EvidenceRefusal
import skirout.editor.v1.evidence.ReadEngineEvidenceRequest
import skirout.editor.v1.evidence.ReadEngineEvidenceResponse
import skirout.editor.v1.evidence.ReadEvidenceRequest
import skirout.editor.v1.evidence.ReadEvidenceResponse
import java.time.Clock
import java.time.Duration
import java.time.Instant
import java.util.UUID
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toKotlinDuration
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/**
 * Lets a panel tab read the evidence of an engine. The user is the one the broker bound into the subject and the tab must
 * be a session this engine holds of that user. This engine asks its parts first, so whoever may not read learns nothing
 * of the player, and the engine whose evidence it is asks its own again.
 *
 * A reader follows a lane through [following], which has a key only while the last read of that tab was permitted.
 */
@Suppress("LongParameterList") // The gateway needs both routing scopes until the host supplies a bound route.
class EvidenceGateway(
    private val holding: Holding,
    private val evidence: EngineEvidence,
    private val graph: EngineGraph,
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val service: String,
    private val clock: Clock = Clock.systemUTC(),
) : RuntimeRegistrar {
    private data class Pane(
        val tab: Session,
        val lane: EvidenceLane,
        val engine: EngineId,
    )

    private class Followed(
        val inspection: Inspection,
        val until: Instant,
    )

    /** Pending reads belong to this grant too. Revocation detaches them before awaiting any close. */
    private class Grant {
        val id = UUID.randomUUID().toString()
        val watches = mutableMapOf<EngineId, Followed>()
        var pending = 0
    }

    private val grants = mutableMapOf<InspectionRequest, Grant>()
    private val changes = MutableStateFlow(0L)

    /** Answers the panel until cancelled. */
    suspend fun serve(): Nothing =
        messaging.serveEach(PARALLELISM) { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes {
                unary(scope.evidenceRead, PARALLELISM) { call -> handle(session, call.address.userId, call.request) }
            }
        }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    /**
     * The value that moves when [engine] has newer evidence of [lane] than [tab] read. Null once a read was refused or none
     * came in time: then the tab must read again, which opens a new one. Give the user its number and never the key.
     */
    fun following(
        tab: Session,
        lane: EvidenceLane,
        engine: EngineId,
    ): LiveKey<EvidenceAdvanced>? = active(Pane(tab, lane, engine))?.let { EvidenceAdvancedKey(Engine(engine), it.inspection) }

    private fun active(pane: Pane): Followed? =
        synchronized(grants) { grants[InspectionRequest(pane.tab, pane.lane)]?.watches?.get(pane.engine) }
            ?.takeIf { pane.tab in holding.held && it.until > clock.instant() }

    /** Follow only the grant of this tab. Renewal moves the deadline without reopening the same key. */
    internal fun keys(
        tab: Session,
        lane: EvidenceLane,
        engine: EngineId,
    ): Flow<LiveKey<EvidenceAdvanced>?> {
        val pane = Pane(tab, lane, engine)
        return channelFlow {
            changes
                .map { active(pane) }
                .distinctUntilChanged()
                .collectLatest { current ->
                    send(current?.let { EvidenceAdvancedKey(Engine(engine), it.inspection) })
                    if (current != null) {
                        // Only the read renews the lease. A mounted view cannot extend it.
                        @Suppress("ForbiddenMethodCall/engineWaits")
                        delay(Duration.between(clock.instant(), current.until).toKotlinDuration())
                        send(null)
                    }
                }
        }.distinctUntilChanged()
    }

    private fun begin(key: InspectionRequest): Grant =
        synchronized(grants) {
            val now = clock.instant()
            grants.values.removeIf { grant ->
                grant.watches.values.removeIf { it.until <= now }
                grant.pending == 0 && grant.watches.isEmpty()
            }
            grants.getOrPut(key) { Grant() }.also { it.pending++ }
        }

    private fun finish(
        key: InspectionRequest,
        grant: Grant,
    ) = synchronized(grants) {
        grant.pending--
        if (grant.pending == 0 && grant.watches.isEmpty()) grants.remove(key, grant)
    }

    private suspend fun handle(
        messages: HostedMessagingSession,
        user: String,
        request: ReadEvidenceRequest,
    ): ReadEvidenceResponse {
        // A blank tab is no session at all.
        val tab =
            request.tab.value
                .takeIf(String::isNotBlank)
                ?.let { Session(Protagonist(PrincipalId(PrincipalId.USER, user)), SessionId(it)) }
        if (tab == null) return refused(EvidenceRefusal.UNKNOWN_TAB)
        if (tab !in holding.held) {
            revoke(messages, tab)
            return refused(EvidenceRefusal.UNKNOWN_TAB)
        }
        val lane = request.lane.toLane() ?: return refused(EvidenceRefusal.NOT_PERMITTED)
        val key = InspectionRequest(tab, lane)
        val grant = begin(key)
        try {
            checkAccess(messages, key, grant)?.let { return refused(it) }
            val engine =
                when (val named = request.engine?.value) {
                    null -> choose(lane) { return refused(it) }
                    else -> runCatching { EngineId(named) }.getOrNull() ?: return refused(EvidenceRefusal.UNREACHABLE)
                }
            return read(messages, Pane(tab, lane, engine), request, grant)
        } finally {
            finish(key, grant)
        }
    }

    private suspend fun checkAccess(
        messages: HostedMessagingSession,
        key: InspectionRequest,
        grant: Grant,
    ): EvidenceRefusal? {
        val allowed = evidence.permits(key)
        if (key.viewer !in holding.held) {
            revoke(messages, key.viewer)
            return EvidenceRefusal.UNKNOWN_TAB
        }
        if (synchronized(grants) { grants[key] !== grant }) return EvidenceRefusal.NOT_PERMITTED
        if (allowed) return null
        revoke(messages, key.viewer, grant)
        return EvidenceRefusal.NOT_PERMITTED
    }

    private suspend inline fun choose(
        lane: EvidenceLane,
        refuse: (EvidenceRefusal) -> Nothing,
    ): EngineId {
        if (lane !is EvidenceLane.Player) refuse(EvidenceRefusal.NOT_HELD)
        // The caller waits for its answer and holds nothing of the game.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val holders = withTimeoutOrNull(ANSWER_WITHIN) { graph.await(HoldersOf(lane.protagonist)) } ?: refuse(EvidenceRefusal.UNREACHABLE)
        if (holders.isEmpty()) refuse(EvidenceRefusal.NOT_HELD)
        return holders.singleOrNull() ?: refuse(EvidenceRefusal.AmbiguousWrapper(holders.map { WireEngineId(value = it.value) }))
    }

    private suspend fun read(
        messages: HostedMessagingSession,
        pane: Pane,
        request: ReadEvidenceRequest,
        grant: Grant,
    ): ReadEvidenceResponse {
        val key = InspectionRequest(pane.tab, pane.lane)
        val answer = if (pane.engine == holding.engine.id) readHere(pane, request, grant) else readThere(messages, pane, request, grant)
        if (answer is Answer.Refused) {
            synchronized(grants) {
                if (grant.watches.remove(pane.engine) != null) changes.value++
            }
            return refused(answer.refusal)
        }
        val page = answer as Answer.Page
        val watch = Followed(Inspection(page.inspection), page.page.expires)
        val refusal = checkAccess(messages, key, grant)
        synchronized(grants) {
            if (refusal == null && grants[key] === grant) {
                grant.watches[pane.engine] = watch
                changes.value++
                return ReadEvidenceResponse.createPage(engine = WireEngineId(value = pane.engine.value), page = page.page)
            }
        }
        close(messages, pane.engine, watch)
        return refused(refusal ?: EvidenceRefusal.NOT_PERMITTED)
    }

    private suspend fun readHere(
        pane: Pane,
        request: ReadEvidenceRequest,
        grant: Grant,
    ): Answer =
        when (val answer = evidence.readForPanel(pane.tab, pane.lane, request.after, request.limit, grant.id)) {
            is InspectionAnswer.Page -> Answer.Page(answer.page.toWire(), answer.inspection.id)
            InspectionAnswer.NotPermitted -> Answer.Refused(EvidenceRefusal.NOT_PERMITTED)
            InspectionAnswer.Saturated -> Answer.Refused(EvidenceRefusal.SATURATED)
        }

    private suspend fun readThere(
        messages: HostedMessagingSession,
        pane: Pane,
        request: ReadEvidenceRequest,
        grant: Grant,
    ): Answer {
        val asked =
            ReadEngineEvidenceRequest.createRead(
                viewer = pane.tab.toWire(),
                grant = grant.id,
                lane = pane.lane.toWire(),
                after = request.after,
                limit = request.limit,
            )
        return when (val answer = messages.ask(pane.engine, asked)) {
            is ReadEngineEvidenceResponse.PageWrapper -> Answer.Page(answer.value.page, answer.value.inspection)
            is ReadEngineEvidenceResponse.RefusedErrorWrapper -> Answer.Refused(answer.value)
            else -> Answer.Refused(EvidenceRefusal.UNREACHABLE)
        }
    }

    /** Detach pending reads and hints before any network call. An unreachable recorder still has its lease. */
    private suspend fun revoke(
        messages: HostedMessagingSession,
        tab: Session,
        grant: Grant? = null,
    ) = coroutineScope {
        val retired =
            synchronized(grants) {
                val matches = grants.filter { (key, value) -> key.viewer == tab && (grant == null || value === grant) }
                if (grants.keys.removeAll(matches.keys)) changes.value++
                matches.values.flatMap { it.watches.toList() }
            }
        retired.forEach { (engine, watch) -> launch { close(messages, engine, watch) } }
    }

    private suspend fun close(
        messages: HostedMessagingSession,
        engine: EngineId,
        watch: Followed,
    ) {
        if (engine == holding.engine.id) {
            evidence.close(watch.inspection)
        } else {
            messages.ask(engine, ReadEngineEvidenceRequest.CloseWrapper(watch.inspection.id))
        }
    }

    private suspend fun HostedMessagingSession.ask(
        engine: EngineId,
        request: ReadEngineEvidenceRequest,
    ): ReadEngineEvidenceResponse? {
        val scope = RealmServiceRouteScope(organizationId, realm, service)
        val address = EngineEvidenceAddress(scope, engine.value)
        val result = communicator.request(scope.engineEvidence(engine.value), address, request, timeout = ANSWER_WITHIN)
        return (result as? CommunicationResult.Success)?.value
    }

    private fun refused(refusal: EvidenceRefusal) = ReadEvidenceResponse.RefusedErrorWrapper(refusal)

    private sealed interface Answer {
        class Page(
            val page: EvidencePage,
            val inspection: String,
        ) : Answer

        class Refused(
            val refusal: EvidenceRefusal,
        ) : Answer
    }

    private companion object {
        const val PARALLELISM = 32

        /** Below the panel's request timeout. */
        val ANSWER_WITHIN = 5.seconds
    }
}
