package com.typewritermc.playtest

import com.typewritermc.playtest.wire.chatLine
import com.typewritermc.playtest.wire.perception
import com.typewritermc.playtest.wire.text
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.withTimeout
import skirout.harness.v1.wire.KeyboardKey
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

val AwayTest by testSuite {
    test("a window that checks a player who quit is refused, naming the player") {
        val game = StandInGame()

        val refused =
            game.attempt.outcome {
                player.quit()
                eventually(5.seconds) { player sees chat("Hello") }
            }

        refused.shouldBeInstanceOf<RequirementRefused>().message shouldContain
            "${game.player.name} quit and is not on Paper; rejoin it before a window checks it"
    }

    test("an input of a player who quit is refused instead of waiting for a client that is not on Paper") {
        val pressed =
            StandInGame().attempt.outcome {
                player.quit()
                player.press(KeyboardKey.E)
            }

        pressed.shouldBeInstanceOf<RequirementRefused>().message shouldContain "quit and is not on Paper"
    }

    test("a player who quit cannot quit again, and a player on Paper cannot rejoin") {
        val twice =
            StandInGame().attempt.outcome {
                player.quit()
                player.quit()
            }
        val unquit = StandInGame().attempt.outcome { player.rejoin() }

        twice.shouldBeInstanceOf<RequirementRefused>().message shouldContain "already quit"
        unquit.shouldBeInstanceOf<RequirementRefused>().message shouldContain "is on Paper; only a player who quit can rejoin"
    }

    test("a step the game never answers fails the attempt once its limit ran out, naming the step and what it waited for") {
        val game = StandInGame(answerLimit = 200.milliseconds).apply { silent = true }

        val hung = withTimeout(10.seconds) { game.attempt.outcome { player.quit() } }

        hung.shouldBeInstanceOf<StepUnanswered>().message shouldContain "quit ${game.player.name}: no answer within 200ms"
    }

    test("a player who rejoined is checked again, counting only what it perceives after the rejoin") {
        val game = StandInGame()

        val passed =
            game.attempt.outcome {
                player.quit()
                game.perceive { perception(it).copy(texts = listOf(text("chat", "Hello")), chat = listOf(chatLine(it, "Hello"))) }
                player.rejoin()
                game.perceive { perception(it).copy(texts = listOf(text("chat", "Back")), chat = listOf(chatLine(it, "Back"))) }
                eventually(5.seconds) { player sees chat("Back") }
            }
        val missed =
            StandInGame().let { early ->
                early.attempt.outcome {
                    player.quit()
                    early.perceive { perception(it).copy(texts = listOf(text("chat", "Hello")), chat = listOf(chatLine(it, "Hello"))) }
                    player.rejoin()
                    eventually(100.milliseconds) { player sees chat("Hello") }
                }
            }

        passed shouldBe null
        missed.shouldBeInstanceOf<WindowMissed>()
    }
}
