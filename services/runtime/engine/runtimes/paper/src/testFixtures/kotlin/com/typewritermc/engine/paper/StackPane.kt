package com.typewritermc.engine.paper

import com.typewritermc.engine.delivery.toWire
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.viewWatch
import com.typewritermc.services.libs.communicator.contract.WatchMessage
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.view.FollowState
import skirout.editor.v1.view.ViewChanged
import skirout.editor.v1.view.ViewPick
import skirout.editor.v1.view.WatchViewRequest
import skirout.editor.v1.view.WatchViewResponse
import skirout.editor.v1.view.WatchedState
import skirout.editor.v1.view.WatchedValues
import skirout.kernel.v1.session_id.SessionId
import java.util.UUID
import kotlin.time.Duration.Companion.seconds

/** An open pane of a [StackTab], as the panel's following pane is one. */
class StackPane internal constructor(
    private val stack: StackConnection,
    private val actor: RealmActorRouteScope,
    private val tab: String,
    private val codec: StoredCodec,
) {
    private val id = UUID.randomUUID().toString()
    private val changes = MutableStateFlow(emptyList<ViewChanged.Change>())
    internal val opened = CompletableDeferred<WatchViewResponse>()

    /** Every pick this pane got so far. */
    val picks: List<ViewPick> get() = changes.value.filterIsInstance<ViewChanged.Change.PickedWrapper>().map { it.value }

    /** Asks [player] to share what they pick with this tab, and to hand it to this pane. */
    suspend fun follow(player: Session) {
        val answer = request(WatchViewRequest.Action.createFollow(gateway = gateway(), player = player.toWire()))
        check(answer == WatchViewResponse.DONE) { "the follow got $answer" }
    }

    /** Waits until the pane is told a follow state that [matches]. */
    suspend fun awaitFollow(matches: (FollowState) -> Boolean): FollowState =
        await("follow state") { all -> all.filterIsInstance<ViewChanged.Change.FollowWrapper>().map { it.value }.firstOrNull(matches) }

    /** Waits until the pane got [count] picks. */
    suspend fun awaitPicks(count: Int): List<ViewPick> = await("$count picks") { picks.takeIf { it.size >= count } }

    /** Waits until the newest values the pane shows are [expected], in any order. */
    suspend fun awaitValues(vararg expected: Live): List<Live> =
        await("values ${expected.toList()}") { all ->
            val newest = all.filterIsInstance<ViewChanged.Change.ValuesWrapper>().lastOrNull()?.value
            val shown = (newest?.state as? WatchedState.PresentWrapper)?.value?.map { codec.live(it.value) }
            shown?.takeIf { it.toSet() == expected.toSet() }
        }

    private suspend fun <T : Any> await(
        what: String,
        find: (List<ViewChanged.Change>) -> T?,
    ): T =
        try {
            withTimeout(WITHIN) { changes.mapNotNull(find).first() }
        } catch (missed: TimeoutCancellationException) {
            throw IllegalStateException("the pane got no $what, only ${changes.value}", missed)
        }

    internal suspend fun hear(
        events: List<TypeDefinitionId>,
        values: List<WatchedValues>,
    ) {
        val open = about(WatchViewRequest.Action.createOpen(values = values, events = events, evidence = emptyList()))
        stack.communicator.watch(actor.viewWatch, actor, open).collect { result ->
            when (result) {
                is CommunicationResult.Failure -> {
                    error("the pane's watch failed: ${result.error}")
                }

                is CommunicationResult.Success -> {
                    when (val message = result.value) {
                        is WatchMessage.Initial -> opened.complete(message.value)
                        is WatchMessage.Update -> if (message.value.view == id) changes.update { it + message.value.change }
                    }
                }
            }
        }
    }

    internal suspend fun renew() {
        while (true) {
            delay(RENEW)
            request(WatchViewRequest.Action.createRenew(gateway = gateway()))
        }
    }

    private suspend fun gateway(): String = (opened.await() as WatchViewResponse.OpenedWrapper).value.gateway

    private fun about(action: WatchViewRequest.Action) = WatchViewRequest(tab = SessionId(value = tab), view = id, action = action)

    private suspend fun request(action: WatchViewRequest.Action): WatchViewResponse =
        when (val result = stack.communicator.request(actor.viewWatch.initial, actor, about(action))) {
            is CommunicationResult.Success -> result.value
            is CommunicationResult.Failure -> error("the pane's request failed: ${result.error}")
        }

    private companion object {
        val WITHIN = 15.seconds
        val RENEW = 10.seconds
    }
}
