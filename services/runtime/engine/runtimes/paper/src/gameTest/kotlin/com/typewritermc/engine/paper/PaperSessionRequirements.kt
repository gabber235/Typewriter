package com.typewritermc.engine.paper

import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Players
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import com.typewritermc.services.libs.communicator.kv.LeaseState
import de.infix.testBalloon.framework.core.testSuite
import java.time.Instant
import java.time.temporal.ChronoUnit

/** The service of the shared Paper's loader, as the stack's engine binder names slot 0. */
private const val SHARED_PAPER = "game_paper_0"

// The shared Paper's engine runs before any requirement here claims a player: the pool lends no player of a
// Paper before its first rollout is active.
val PaperSessionRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-S1",
        "a player who joins the game Paper has a session in the stack's Realm, held by that Paper's engine",
    ) {
        StackObserver.fromEnvironment().use { observer ->
            val engine = observer.engineId(SHARED_PAPER)
            player.quit()
            player.rejoin()
            within(20.ticks) {
                state("the player's session is held by the shared Paper's engine") {
                    observer.session(player.uuid)?.holder == engine
                }
            }
        }
    }

    requirement(
        "GAME-S2",
        "a player who quits and rejoins the game Paper keeps their session and when it began",
    ) {
        StackObserver.fromEnvironment().use { observer ->
            val engine = observer.engineId(SHARED_PAPER)
            val before = observer.session(player.uuid) ?: error("the player had no session before quitting")

            player.quit()
            player.rejoin()
            within(20.ticks) {
                state("the session is held by the shared Paper's engine since it first began") {
                    val session = observer.session(player.uuid)
                    session != null && session.holder == engine && session.value.since == before.value.since
                }
                never.state("the session is gone") { observer.session(player.uuid) == null }
            }
        }
    }

    requirement(
        "GAME-S3",
        "a player who quits leaves their session with no holder, still alive for a rejoin or a server move, naming the engine they left",
        // The other player stays on Paper, so Paper runs the ticks the window counts while the leaver is away.
        players = Players.count(2),
    ) {
        val (leaver, _) = players
        StackObserver.fromEnvironment().use { observer ->
            val engine = observer.engineId(SHARED_PAPER)
            observer.session(leaver.uuid) ?: error("the player had no session before quitting")

            leaver.quit()
            within(20.ticks) {
                state("the session is alive, held by no engine, and names the shared Paper's engine as the one left") {
                    (observer.session(leaver.uuid)?.state as? LeaseState.Vacant)?.last == engine
                }
            }
        }
    }

    requirement(
        "GAME-S4",
        "a player who rejoins holds the session with a new claim of this engine, stamped after they left",
    ) {
        StackObserver.fromEnvironment().use { observer ->
            val engine = observer.engineId(SHARED_PAPER)
            player.quit()
            val left = Instant.now().truncatedTo(ChronoUnit.MILLIS)

            player.rejoin()
            within(20.ticks) {
                state("the session is held by this engine with a claim stamped after the player left") {
                    val held = observer.session(player.uuid)?.state as? LeaseState.Held
                    held != null && held.holder == engine && held.claimed >= left && held.claimed <= Instant.now()
                }
            }
        }
    }
}
