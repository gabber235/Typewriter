package com.typewritermc.engine.panel

import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.observation.EventWatch
import com.typewritermc.engine.observation.Mirrored
import com.typewritermc.engine.observation.Observation
import com.typewritermc.engine.observation.Observations
import com.typewritermc.engine.observation.Observed
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.transform
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import skirout.editor.v1.view.FollowState
import skirout.editor.v1.view.ViewChanged
import skirout.editor.v1.view.ViewPick
import skirout.editor.v1.view.WatchedState
import skirout.editor.v1.view.WatchedValue
import kotlin.time.TimeMark
import skirout.kernel.v1.session_id.EngineId as WireEngineId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** Where the updates of a view go. False when one was lost, which ends the view: its tab then opens a new one. */
internal fun interface ViewPublisher {
    suspend fun publish(
        user: String,
        change: ViewChanged,
    ): Boolean
}

/**
 * One open pane of [viewer]'s tab. Everything it watches is closed when it ends, and its changes are numbered and sent
 * one by one in the order they happened. A slow connection holds up only this view, which then skips to the newest values.
 */
internal class OpenView(
    val id: String,
    val viewer: Origin,
    val watches: Admitted.Watches,
    private val parts: Parts,
    deployment: CoroutineScope,
    private val lapsed: (OpenView, EventReason) -> Unit,
) {
    /** What every view of a panel engine works with. */
    class Parts(
        val exposures: ViewExposures,
        val observations: Observations,
        val codec: StoredCodec,
        val evidence: EvidenceGateway,
        val publisher: ViewPublisher,
        /** When a lease issued now would end. */
        val leaseDeadline: () -> TimeMark,
    )

    private val scope = CoroutineScope(deployment.coroutineContext + SupervisorJob(deployment.coroutineContext.job))
    private val changes = Channel<Change>(BUFFERED_CHANGES)

    @Volatile
    private var sequence = 0L

    @Volatile
    private var deadline = parts.leaseDeadline()

    /** The player this view follows or asks to follow. A change of an earlier follow is not sent anymore. */
    @Volatile
    private var follow: Job? = null

    private val sending =
        scope.launch(start = CoroutineStart.LAZY) {
            for (change in changes) {
                if (!change.current()) continue
                if (!send(change.content)) {
                    lapsed(this@OpenView, LOST)
                    return@launch
                }
            }
        }

    fun start() {
        sending.start()
        scope.launch { expire() }
        watches.evidence.forEach { hint -> scope.launch { followEvidence(hint) } }
        watches.values.forEach { watched ->
            scope.launch {
                parts.observations.watch(watched.query).use { watch ->
                    watch.state.collect { changes.send(Change(values(watched, it))) }
                }
            }
        }
    }

    /** A read can replace or revoke a grant while the view stays open, even while a hint waits to be sent. */
    private suspend fun followEvidence(hint: EvidenceHint) {
        val tab = viewer.session
        parts.evidence.keys(tab, hint.lane, hint.engine).collectLatest { key ->
            suspend fun tell(newest: Long?) {
                val change = ViewChanged.Change.createEvidence(watch = hint.id, sequence = newest)
                changes.send(Change(change) { parts.evidence.following(tab, hint.lane, hint.engine) == key })
            }
            if (key == null) {
                tell(null)
            } else {
                parts.observations.watch(key).use { watch ->
                    watch.state.collect { answer -> tell((answer as? Observation.Present)?.value?.value?.sequence) }
                }
            }
        }
    }

    fun renew(): Long {
        deadline = parts.leaseDeadline()
        return sequence
    }

    /** Runs [following] in place of the follow before it. Only its own changes are sent from now on. */
    fun follow(following: suspend Follow.() -> Unit) {
        follow?.cancel()
        val next = scope.launch(start = CoroutineStart.LAZY) { Follow(coroutineContext.job).following() }
        follow = next
        next.start()
    }

    /** Stops following and tells the pane, which another view of the tab may cause. */
    fun unfollow() {
        val before = follow ?: return
        before.cancel()
        follow = null
        scope.launch { changes.send(Change(ViewChanged.Change.FollowWrapper(FollowState.NONE))) }
    }

    /** Ends everything this view watches, and tells its pane [reason] unless the pane closed it itself. */
    fun end(
        reason: EventReason?,
        deployment: CoroutineScope,
    ) {
        deployment.launch {
            scope.coroutineContext.job.cancelAndJoin()
            when (reason) {
                null -> Unit
                NOT_PERMITTED -> send(ViewChanged.Change.DeniedWrapper(reason.toWire()))
                else -> send(ViewChanged.Change.EndedWrapper(reason.toWire()))
            }
        }
    }

    private suspend fun send(content: ViewChanged.Change): Boolean {
        val next = sequence + 1
        val change =
            ViewChanged(
                tab = WireSessionId(value = viewer.session.id.value),
                view = id,
                sequence = next,
                change = content,
            )
        val sent = parts.publisher.publish(viewer.principal.id, change)
        if (sent) sequence = next
        return sent
    }

    private suspend fun expire() {
        while (deadline.hasNotPassedNow()) {
            // A pane that stopped renewing ends its view.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(-deadline.elapsedNow())
        }
        lapsed(this, NOT_RENEWED)
    }

    private fun values(
        watched: WatchedLive,
        observed: Observation<List<Mirrored<Live>>>,
    ): ViewChanged.Change =
        ViewChanged.Change.createValues(
            watch = watched.id,
            state =
                when (observed) {
                    Observation.Loading -> WatchedState.LOADING
                    is Observation.Present -> WatchedState.PresentWrapper(observed.value.map { it.toWire() })
                    is Observation.Absent -> WatchedState.PresentWrapper(emptyList())
                    is Observation.Unavailable -> WatchedState.UnavailableWrapper(observed.reason.toReason().toWire())
                },
        )

    private fun Mirrored<Live>.toWire() =
        WatchedValue(value = parts.codec.encode(value), engine = WireEngineId(value = producer.value), since = since)

    /** One follow of this view, whose changes are dropped once another took its place. */
    inner class Follow(
        private val job: Job,
    ) {
        fun current(): Boolean = job === follow && job.isActive

        suspend fun tell(state: FollowState) = changes.send(Change(ViewChanged.Change.FollowWrapper(state)) { job === follow })

        /** Why this pane would hear no pick of [player], or null when it would. Opens nothing that stays open. */
        suspend fun obstacle(player: Session): EventReason? {
            val open = watches.events.map { parts.observations.watchElsewhere(it.event, player.protagonist) }
            try {
                return open.firstNotNullOfOrNull { it.obstacle() }
            } finally {
                open.forEach { it.close() }
            }
        }

        /** Hands over the picks the player agreed to share with this tab. */
        suspend fun picks(shared: Shared): EventReason {
            val player = shared.player
            val open = watches.events.map { it to parts.observations.watchElsewhere(it.event, player.protagonist) }
            try {
                open.firstNotNullOfOrNull { (_, watch) -> watch.obstacle() }?.let { return it }
                tell(FollowState.FollowingWrapper(player.toWire()))
                return merge(
                    *open
                        .flatMap { (picked, watch) -> listOf(watch.gone(), denied(picked, watch, shared)) }
                        .toTypedArray(),
                    flow { awaitCancellation() },
                ).first()
            } finally {
                open.forEach { (_, watch) -> watch.close() }
            }
        }

        /** Hands over the picks of one event, until this user may not have it anymore. */
        private fun denied(
            picked: PickedEvent,
            watch: EventWatch<Event>,
            shared: Shared,
        ) = watch.occurrences.transform<Observed<Event>, EventReason> { pick ->
            // Null when no server vouches for the connection, which then is not known to be the one that shares.
            val player = shared.player
            if (pick.origin?.session != player || !shared.current()) return@transform
            if (!parts.exposures.permits(picked, viewer)) {
                emit(NOT_PERMITTED)
                return@transform
            }
            changes.send(
                Change(
                    ViewChanged.Change.PickedWrapper(
                        ViewPick(occurrence = pick.occurrence, player = player.toWire(), event = parts.codec.encode(pick.event)),
                    ),
                ) { current() && shared.current() },
            )
        }
    }

    /** Check the grant or follow again when this change reaches the front of the queue. */
    private class Change(
        val content: ViewChanged.Change,
        val current: () -> Boolean = { true },
    )

    companion object {
        private const val BUFFERED_CHANGES = 32
        val NOT_PERMITTED = EventReason("not_permitted", "The user may not see this anymore.")
        val NOT_RENEWED = EventReason("not_renewed", "The pane did not renew its view in time.")
        val LOST = EventReason("update_lost", "An update of the view did not reach the broker.")
    }
}

private fun Observation.Reason.toReason(): EventReason =
    when (this) {
        Observation.Reason.NO_PRODUCER -> EventReason("no_producer", "No running engine works this value out.")
        Observation.Reason.NOT_PORTABLE -> EventReason("not_portable", "This value cannot be read outside its engine.")
        Observation.Reason.AMBIGUOUS -> EventReason("ambiguous", "Several engines give this value.")
        Observation.Reason.DISCONNECTED -> EventReason("disconnected", "The engines cannot be reached now.")
    }
