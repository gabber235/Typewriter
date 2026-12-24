package com.typewritermc.engine.panel

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.toSession
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.held
import com.typewritermc.engine.observation.Observations
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.viewWatch
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import skirout.editor.v1.view.FollowState
import skirout.editor.v1.view.ViewChanged
import skirout.editor.v1.view.ViewRefusal
import skirout.editor.v1.view.WatchViewRequest
import skirout.editor.v1.view.WatchViewResponse
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource
import skirout.editor.v1.event.Session as WireSession

/** How much one tab may keep open, and how long a view lasts that is not renewed. */
data class ViewLimits(
    val lease: Duration = 30.seconds,
    val views: Int = 64,
    val watched: Int = 32,
    /** The ids of ended views a tab cannot use again, so a request that arrives late opens nothing. */
    val retired: Int = 512,
)

/**
 * The open panes of the panel tabs this engine holds: the live values each shows and the player it follows. The user is
 * the one the broker bound into the subject and the tab must be a session of that user, as for [EventGateway]. A view
 * gets only what a part of this engine exposes to its user, asked again at every renewal and before every pick.
 *
 * At most one view of a tab follows a player, so a pick opens in one pane. The player shares with the tab rather than
 * with a view, so another pane or a reload asks no second time, but a pick is only for the view that followed when it
 * happened: it is never kept for a later one.
 *
 * Built once by the panel engine's wiring: each parameter is one collaborator.
 */
@Suppress("LongParameterList")
class EditorViews(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val exposures: ViewExposures,
    observations: Observations,
    codec: StoredCodec,
    private val sharing: PlayerSharing,
    evidence: EvidenceGateway,
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val deployment: CoroutineScope,
    private val limits: ViewLimits = ViewLimits(),
    time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
) : RuntimeRegistrar {
    private val parts = OpenView.Parts(exposures, observations, codec, evidence, ::publish) { time.markNow() + limits.lease }

    /** The tabs with an open view or a player who shares with them. Changed only under its own lock, which waits for nothing. */
    private val tabs = HashMap<Session, Tab>()

    /** Wakes the check for tabs that ended. Claims change under locks this must not take together with its own. */
    private val changed = Channel<Unit>(Channel.CONFLATED)

    /** Answers the panel until cancelled. */
    suspend fun serve(): Unit =
        coroutineScope {
            launch { endWithTabs() }
            messaging.serveEach(PARALLELISM) { session ->
                val scope = RealmRouteScope(session.organizationId, realm)
                communicatorRoutes {
                    watch(scope.viewWatch, PARALLELISM) { call -> handle(call.address.userId, call.request) }
                }
            }
        }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    private suspend fun handle(
        user: String,
        request: WatchViewRequest,
    ): WatchViewResponse {
        // A blank tab is no session at all.
        val tab =
            request.tab.value
                .takeIf(String::isNotBlank)
                ?.let { Session(Protagonist(PrincipalId(PrincipalId.USER, user)), SessionId(it)) }
        if (tab == null || tab !in holding.held) return refused(ViewRefusal.UNKNOWN_TAB)
        if (request.view.isBlank() || request.view.length > ID_LENGTH) return refused(invalid("The view has no valid id."))
        return when (val action = request.action) {
            is WatchViewRequest.Action.OpenWrapper -> open(Origin(tab, tab.protagonist.principal), request.view, action.value)
            is WatchViewRequest.Action.RenewWrapper -> bound(action.value.gateway) { renew(tab, request.view) }
            is WatchViewRequest.Action.FollowWrapper -> bound(action.value.gateway) { follow(tab, request.view, action.value.player) }
            is WatchViewRequest.Action.UnfollowWrapper -> bound(action.value.gateway) { unfollow(tab, request.view) }
            is WatchViewRequest.Action.CloseWrapper -> bound(action.value.gateway) { close(tab, request.view) }
            else -> error("Unknown request about a view")
        }
    }

    private suspend fun bound(
        gateway: String,
        answer: suspend () -> WatchViewResponse,
    ): WatchViewResponse = if (gateway == activation.id) answer() else refused(ViewRefusal.GATEWAY_CHANGED)

    private suspend fun open(
        viewer: Origin,
        id: String,
        asked: WatchViewRequest.Action.Open,
    ): WatchViewResponse {
        if (asked.values.size + asked.events.size + asked.evidence.size > limits.watched) return refused(ViewRefusal.SATURATED)
        val watches =
            when (val admitted = exposures.admit(asked, viewer)) {
                is Admitted.Watches -> admitted
                is Admitted.Refused -> return refused(admitted.refusal)
            }
        val answer =
            synchronized(tabs) {
                val tab = tabs.getOrPut(viewer.session) { Tab() }
                when {
                    id in tab.views || id in tab.retired -> {
                        refused(ViewRefusal.UNKNOWN_VIEW)
                    }

                    tab.views.size >= limits.views -> {
                        refused(ViewRefusal.SATURATED)
                    }

                    else -> {
                        val view = OpenView(id, viewer, watches, parts, deployment, ::end)
                        tab.views[id] = view
                        view.start()
                        val shared = tab.shared?.takeIf { it.current() }
                        WatchViewResponse.createOpened(
                            gateway = activation.id,
                            leaseMilliseconds = limits.lease.inWholeMilliseconds,
                            sharing = shared?.player?.toWire(),
                        )
                    }
                }
            }
        // The tab may have ended while its permission was asked.
        changed.trySend(Unit)
        return answer
    }

    private suspend fun renew(
        tab: Session,
        id: String,
    ): WatchViewResponse {
        val view = viewOf(tab, id) ?: return refused(ViewRefusal.UNKNOWN_VIEW)
        val refusal = exposures.refusalOf(view.watches, view.viewer)
        if (refusal != null) {
            end(view, OpenView.NOT_PERMITTED)
            return refused(refusal)
        }
        return WatchViewResponse.RenewedWrapper(view.renew())
    }

    private fun follow(
        tab: Session,
        id: String,
        wire: WireSession,
    ): WatchViewResponse {
        val player = runCatching { wire.toSession() }.getOrNull() ?: return refused(invalid("The request names no valid player."))
        synchronized(tabs) {
            val state = tabs[tab] ?: return refused(ViewRefusal.UNKNOWN_VIEW)
            val view = state.views[id] ?: return refused(ViewRefusal.UNKNOWN_VIEW)
            if (view.watches.events.isEmpty()) return refused(invalid("The view hears no event."))
            state.follower?.takeIf { it !== view }?.unfollow()
            state.follower = view
            state.followed = player
            view.follow { run(tab, view, player) }
        }
        return WatchViewResponse.DONE
    }

    /** Asks [player] unless they share with [tab] already, and then hands their picks to [view]. */
    private suspend fun OpenView.Follow.run(
        tab: Session,
        view: OpenView,
        player: Session,
    ) {
        val shared = synchronized(tabs) { tabs[tab]?.shared }
        if (shared != null && shared.player == player && shared.current()) {
            forward(view, shared)
        } else {
            val answer =
                sharing.ask(player, view.viewer, obstacle = { obstacle(player) }) { expires ->
                    tell(FollowState.createInvited(player = player.toWire(), expires = expires))
                }
            when (answer) {
                is PlayerSharing.Answer.Not -> return tell(FollowState.EndedWrapper(answer.reason.toWire()))
                is PlayerSharing.Answer.Shares -> if (keep(tab, view, answer.shared)) forward(view, answer.shared)
            }
        }
    }

    private suspend fun OpenView.Follow.forward(
        view: OpenView,
        shared: Shared,
    ) {
        val reason = picks(shared)
        if (reason == OpenView.NOT_PERMITTED) end(view, reason) else tell(FollowState.EndedWrapper(reason.toWire()))
    }

    /** Remembers that a player shares with [tab], in place of an earlier one, until they stop. False once the tab is gone. */
    private fun OpenView.Follow.keep(
        tab: Session,
        view: OpenView,
        shared: Shared,
    ): Boolean {
        synchronized(tabs) {
            val state = tabs[tab]
            if (state == null || state.follower !== view || !current()) {
                shared.close()
                return false
            }
            state.sharing?.cancel()
            state.shared = shared
            state.sharing =
                deployment.launch(start = CoroutineStart.UNDISPATCHED) {
                    val reason = shared.use { it.ended() }
                    stopSharing(tab, shared, reason)
                }
        }
        return true
    }

    private fun stopSharing(
        tab: Session,
        shared: Shared,
        reason: EventReason,
    ) = synchronized(tabs) {
        val state = tabs[tab]
        if (state?.shared !== shared) return@synchronized
        state.shared = null
        state.sharing = null
        // A view that asks another player by now goes on.
        if (state.followed != shared.player) return@synchronized
        state.follower?.follow { tell(FollowState.EndedWrapper(reason.toWire())) }
        state.follower = null
    }

    private fun unfollow(
        tab: Session,
        id: String,
    ): WatchViewResponse {
        synchronized(tabs) {
            val state = tabs[tab]
            val view = state?.views?.get(id) ?: return refused(ViewRefusal.UNKNOWN_VIEW)
            view.unfollow()
            if (state.follower === view) state.follower = null
        }
        return WatchViewResponse.DONE
    }

    /** Also done for a view that is not open, whose late request to open is then refused. */
    private fun close(
        tab: Session,
        id: String,
    ): WatchViewResponse {
        val view =
            synchronized(tabs) {
                val state = tabs.getOrPut(tab) { Tab() }
                state.retire(id)
                state.remove(id)
            }
        view?.end(reason = null, deployment)
        changed.trySend(Unit)
        return WatchViewResponse.DONE
    }

    private fun end(
        view: OpenView,
        reason: EventReason,
    ) {
        val open =
            synchronized(tabs) {
                val state = tabs[view.viewer.session]
                state?.views?.get(view.id) === view && state.remove(view.id) != null
            }
        if (open) view.end(reason, deployment)
    }

    private fun viewOf(
        tab: Session,
        id: String,
    ): OpenView? = synchronized(tabs) { tabs[tab]?.views?.get(id) }

    /** Ends the views of each tab whose session ended, and what players shared with it. */
    private suspend fun endWithTabs() {
        holding.observeClaims { changed.trySend(Unit) }.use {
            changed.trySend(Unit)
            for (change in changed) {
                val held = holding.held
                val ended = synchronized(tabs) { (tabs.keys - held).mapNotNull(tabs::remove) }
                ended.forEach { tab ->
                    tab.sharing?.cancel()
                    tab.views.values.forEach { it.end(reason = null, deployment) }
                }
            }
        }
    }

    private suspend fun publish(
        user: String,
        change: ViewChanged,
    ): Boolean {
        val session = messaging.value ?: return false
        val actor = RealmActorRouteScope(session.organizationId, realm, user)
        return session.communicator.publishUpdate(actor.viewWatch, actor, change) is CommunicationResult.Success
    }

    /** What is open in one tab. [retired] keeps the newest ids of its ended views. */
    private inner class Tab {
        val views = HashMap<String, OpenView>()
        val retired = LinkedHashSet<String>()

        /** The one view that hears picks, and the player it follows or asks. */
        var follower: OpenView? = null
        var followed: Session? = null

        /** The player who shares with this tab, and the job that waits for them to stop. */
        var shared: Shared? = null
        var sharing: Job? = null

        fun remove(id: String): OpenView? {
            val view = views.remove(id) ?: return null
            retire(id)
            if (follower === view) follower = null
            return view
        }

        fun retire(id: String) {
            retired.add(id)
            if (retired.size > limits.retired) retired.remove(retired.first())
        }
    }

    private companion object {
        const val PARALLELISM = 256
        const val ID_LENGTH = 128
    }
}

private fun refused(refusal: ViewRefusal): WatchViewResponse = WatchViewResponse.RefusedErrorWrapper(refusal)
