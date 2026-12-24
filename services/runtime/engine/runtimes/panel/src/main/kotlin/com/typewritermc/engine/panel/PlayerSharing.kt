package com.typewritermc.engine.panel

import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.observation.EventWatch
import com.typewritermc.engine.observation.Observation
import com.typewritermc.engine.observation.Observations
import com.typewritermc.engine.session.Holds
import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.views.FollowAccepted
import com.typewritermc.engine.views.FollowInvited
import com.typewritermc.engine.views.FollowRevoked
import com.typewritermc.engine.views.FollowStarted
import com.typewritermc.events.Delivered
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.formula.eval.NoAnswerYet
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Session
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.withTimeoutOrNull
import java.security.SecureRandom
import java.time.Clock
import java.time.Duration
import java.time.Instant
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration
import kotlin.time.toKotlinDuration

/**
 * Asks players in the game whether they share what they pick with a tab. Choosing a player in the panel shares nothing:
 * the player accepts with a code that works once, for that player, that tab and a short while.
 */
class PlayerSharing(
    private val delivery: EngineDelivery,
    private val observations: Observations,
    private val names: MemberNames,
    private val graph: EngineGraph,
    private val clock: Clock = Clock.systemUTC(),
    private val codes: () -> String = ::randomCode,
) {
    /**
     * Asks [player] on behalf of [viewer], and waits for the answer. Asks nothing when [obstacle] gives a reason the
     * player's yes would be for nothing. [asked] hears when the player has the question.
     */
    internal suspend fun ask(
        player: Session,
        viewer: Origin,
        obstacle: suspend () -> EventReason?,
        asked: suspend (expires: Instant) -> Unit,
    ): Answer {
        // Followed before the player is asked, so a player who takes it back at once is heard.
        val revoked = observations.watchElsewhere(FollowRevoked::class, player.protagonist)
        var kept = false
        try {
            val answer =
                observations.watchElsewhere(FollowAccepted::class, player.protagonist).use { accepted ->
                    // Checked first: while both answers can still be heard afterwards, the player's server is there.
                    val missing = obstacle()
                    when {
                        !accepted.confirmed() || !revoked.confirmed() -> Answer.Not(UNREACHABLE)
                        missing != null -> Answer.Not(missing)
                        else -> invite(player, viewer, accepted, revoked, asked)
                    }
                }
            kept = answer is Answer.Shares
            return answer
        } finally {
            if (!kept) revoked.close()
        }
    }

    private suspend fun invite(
        player: Session,
        viewer: Origin,
        accepted: EventWatch<FollowAccepted>,
        revoked: EventWatch<FollowRevoked>,
        asked: suspend (expires: Instant) -> Unit,
    ): Answer {
        val asker = names.of(viewer.principal)

        // The game can reuse the same session id on a later login.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val holds = withTimeoutOrNull(CONFIRM_WITHIN) { graph.await(HoldsOf(player)) }
        if (holds == null || player !in holds.elsewhere) return Answer.Not(UNREACHABLE)
        val shared = Shared(player, revoked, graph, holds)
        val code = codes()
        val expires = clock.instant().plus(ANSWER_WITHIN.toJavaDuration())
        val invited =
            delivery
                .send(
                    FollowInvited(player.protagonist, asker, code),
                    player.protagonist,
                    SendTo.Connection(player),
                    viewer,
                    publication = null,
                    deadline = expires,
                ).await()
        if (!invited.reached()) return Answer.Not(UNREACHABLE)
        asked(expires)
        // The time a player has to answer.
        @Suppress("ForbiddenMethodCall/engineWaits")
        withTimeoutOrNull(Duration.between(clock.instant(), expires).toKotlinDuration()) {
            accepted.occurrences.first { it.origin?.session == player && it.event.code == code }
        } ?: return Answer.Not(NO_ANSWER)
        if (!shared.current()) return Answer.Not(LEFT)
        // Only tells the player, so the follow does not wait for it.
        delivery.send(FollowStarted(player.protagonist), player.protagonist, SendTo.Connection(player), viewer, publication = null)
        return Answer.Shares(shared)
    }

    internal sealed interface Answer {
        class Shares(
            val shared: Shared,
        ) : Answer

        class Not(
            val reason: EventReason,
        ) : Answer
    }

    internal companion object {
        val UNREACHABLE = EventReason("player_unreachable", "The player is not connected to a server that can ask them.")
        val NOTHING_TO_FOLLOW = EventReason("nothing_to_follow", "The player's server has no tool to select something with.")
        val NO_ANSWER = EventReason("no_answer", "The player did not accept in time.")
        val LEFT = EventReason("player_left", "The player left.")
        val REVOKED = EventReason("sharing_stopped", "The player stopped sharing.")
        private val ANSWER_WITHIN = 60.seconds
    }
}

/** That [player] shares what they pick with one tab, until they take it back or leave. */
internal class Shared(
    val player: Session,
    private val revoked: EventWatch<FollowRevoked>,
    private val graph: EngineGraph,
    private val holds: Holds,
) : AutoCloseable by revoked {
    /** Check again as a pick leaves the queue, even when the end of this connection is still being processed. */
    fun current(): Boolean {
        try {
            return graph.read(HoldsOf(player)) == holds
        } catch (_: NoAnswerYet) {
            // Until the session follow catches up we cannot verify the player's consent.
            return false
        }
    }

    private fun disconnected(): Flow<EventReason> =
        flow {
            graph.await(ConnectionEnded(player, holds))
            emit(PlayerSharing.LEFT)
        }

    /** Waits until the player no longer shares and says why. Not hearing the player anymore ends it too. */
    suspend fun ended(): EventReason =
        merge(revoked.occurrences.map { PlayerSharing.REVOKED }, revoked.gone(), disconnected())
            .first()
}

/** HoldsOf a session includes the specific claim and activation that accepted, even across a fast rejoin. */
private data class ConnectionEnded(
    val player: Session,
    val holds: Holds,
) : Query<EngineState, Unit> {
    context(reads: QueryReads<EngineState>)
    override fun compute() {
        if (reads.read(HoldsOf(player)) == holds) throw NotLoaded("The end of the player connection")
    }
}

/** Says that the player left once nobody holds what this watches. A player who moves between servers is waited for. */
internal fun EventWatch<*>.gone(): Flow<EventReason> =
    state.filter { it is Observation.Absent || it is Observation.Unavailable }.map { PlayerSharing.LEFT }

/** Waits until the player's server confirmed this watch, so nothing the player does from now on is missed. */
internal suspend fun EventWatch<*>.confirmed(): Boolean = settled() is Observation.Present<*>

/**
 * Why nothing would be heard of the picks this watches, or null once it is confirmed. Nobody raising them looks the same
 * as nobody holding the player, so the caller must know that the player's server is there.
 */
internal suspend fun EventWatch<*>.obstacle(): EventReason? =
    when (settled()) {
        is Observation.Present<*> -> null
        Observation.Unavailable(Observation.Reason.NO_PRODUCER) -> PlayerSharing.NOTHING_TO_FOLLOW
        else -> PlayerSharing.UNREACHABLE
    }

/** What this watch says once it is no longer loading, or null when that takes too long. */
private suspend fun EventWatch<*>.settled(): Observation<*>? =
    // The caller serves a view, which ends with its tab.
    @Suppress("ForbiddenMethodCall/engineWaits")
    withTimeoutOrNull(CONFIRM_WITHIN) { state.first { it !is Observation.Loading } }

private fun SendResult.reached(): Boolean = this is SendResult.Answered && Delivered.Done in outcomes.values

private val CONFIRM_WITHIN = 10.seconds

/** Without letters and digits that look alike. */
private const val CODE_LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
private const val CODE_LENGTH = 6
private val random = SecureRandom()

private fun randomCode(): String = String(CharArray(CODE_LENGTH) { CODE_LETTERS[random.nextInt(CODE_LETTERS.length)] })
