package com.typewritermc.engine.panel

import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.session.Online
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.events.EventReason
import com.typewritermc.formula.eval.NoAnswerYet
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import com.typewritermc.services.libs.communicator.kv.LeaseState

/**
 * The connection of [player] that one follow is about. It goes on when the player moves to another server, and ends when
 * they leave or connect to the same server again, although Minecraft gives the new connection the same session id.
 */
internal class FollowedConnection private constructor(
    val player: Session,
    private val graph: EngineGraph,
    @Volatile private var hold: LeaseState.Held<EngineId>,
) {
    /** Whether a server holds this connection now, asked again as a pick leaves the queue before the end was noticed. */
    fun current(): Boolean {
        val now =
            try {
                graph.read(HoldsOf(player)).elsewhere[player]
            } catch (_: NoAnswerYet) {
                // Until the sessions of the player are known again nobody can vouch for this connection.
                return false
            }
        return now != null && (now == hold || now.moved())
    }

    /** Waits until the connection ended. */
    suspend fun ended(): EventReason {
        while (true) {
            val next = graph.await(NextHold(player, hold))
            if (next == null || !next.moved()) return LEFT
            hold = next
        }
    }

    /** A new claim of the same server is a new connection. */
    private fun LeaseState.Held<EngineId>.moved(): Boolean = holder != hold.holder

    companion object {
        val LEFT = EventReason("player_left", "The player left.")

        /** The connection of [player], also when they are between two servers now, or null when they are not online. */
        suspend fun of(
            player: Session,
            graph: EngineGraph,
        ): FollowedConnection? = graph.await(NextHold(player, before = null))?.let { FollowedConnection(player, graph, it) }
    }
}

/** The first hold of another engine on [player] that is not [before], or null once their session is gone. */
private data class NextHold(
    val player: Session,
    val before: LeaseState.Held<EngineId>?,
) : Query<EngineState, LeaseState.Held<EngineId>?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LeaseState.Held<EngineId>? {
        val held = reads.read(HoldsOf(player)).elsewhere[player]
        if (held == null && !reads.read(Online(player))) return null
        if (held == null || held == before) throw NotLoaded("The next server of the player")
        return held
    }
}
