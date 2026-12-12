package com.typewritermc.playtest

import com.typewritermc.playtest.Window.Verdict.Held
import com.typewritermc.playtest.Window.Verdict.Open
import com.typewritermc.playtest.Window.Verdict.Passed
import com.typewritermc.playtest.wire.camera
import com.typewritermc.playtest.wire.chatLine
import com.typewritermc.playtest.wire.item
import com.typewritermc.playtest.wire.perception
import com.typewritermc.playtest.wire.said
import com.typewritermc.playtest.wire.text
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.comparables.shouldBeGreaterThanOrEqualTo
import io.kotest.matchers.comparables.shouldBeLessThan
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

val WindowTest by testSuite {
    val steve = GamePlayer("gv-1", UUID(0, 1))
    val alex = GamePlayer("gv-2", UUID(0, 2))

    test("eventually passes at the record that shows its check, without waiting out its timeout") {
        val game = StandInGame()
        val started = TimeSource.Monotonic.markNow()

        val passed =
            coroutineScope {
                launch {
                    delay(50.milliseconds)
                    game.perceive { said(it, "Hello") }
                }
                game.attempt.outcome {
                    probe.chat(player, "Hello")
                    eventually(30.seconds) { player sees chat("Hello") }
                }
            }

        passed shouldBe null
        started.elapsedNow() shouldBeLessThan 10.seconds
    }

    test("eventually passes at once on a record that arrived after the stimulus before it began waiting") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }

        val passed =
            game.attempt.outcome {
                probe.chat(player, "Hello")
                eventually(30.seconds) { player sees chat("Hello") }
            }

        passed shouldBe null
    }

    test("a record that arrived as the time ran out is judged, never dropped") {
        val game = StandInGame().apply { reacts = { said(it, "Hello") } }

        val passed =
            game.attempt.outcome {
                probe.chat(player, "Hello")
                eventually(Duration.ZERO) { player sees chat("Hello") }
            }

        passed shouldBe null
    }

    test("eventually fails once its wall clock timeout ran out, naming each check not held and what the player last saw") {
        val game = StandInGame().apply { reacts = { said(it, "Bye") } }
        val started = TimeSource.Monotonic.markNow()

        val missed =
            game.attempt.outcome {
                probe.chat(player, "Bye")
                eventually(200.milliseconds) { player sees chat("Hello") }
            }

        started.elapsedNow() shouldBeGreaterThanOrEqualTo 200.milliseconds
        val report = missed.shouldBeInstanceOf<WindowMissed>().report
        report shouldContain "gv-1 did not see chat \"Hello\" within 200ms"
        report shouldContain "gv-1 last saw chat \"Bye\""
    }

    test("a failure says so when the player saw nothing since the attempt began") {
        val window = window(listOf(Check(steve, chat("Hello"))))

        window.timedOut(1.seconds).report shouldContain "gv-1 last saw nothing"
    }

    test("a never check fails at the first record after the stimulus that shows its fact, naming what the player saw") {
        val window = window(listOf(Check(steve, chat("Bank: 1"))), nevers = listOf(Check(alex, anyChat())))

        window.perceived(alex, perception(6)) shouldBe Open
        val missed = window.perceived(alex, said(7, "Bank: 1")).shouldBeInstanceOf<Window.Verdict.Missed>()

        missed.report shouldContain "gv-2 saw chat \"Bank: 1\" after the stimulus; it must never see any chat"
    }

    test("a never player's record after the positive checks held still fails the window, up to the record covering its marker") {
        val window = window(listOf(Check(steve, chat("Bank: 1"))), nevers = listOf(Check(alex, anyChat())))

        window.perceived(steve, said(6, "Bank: 1")) shouldBe Held(setOf(alex))
        window.confirm(mapOf(alex to 8)) shouldBe Held(setOf(alex))
        val missed = window.perceived(alex, said(7, "Bank: 1")).shouldBeInstanceOf<Window.Verdict.Missed>()

        missed.report shouldContain "gv-2 saw chat \"Bank: 1\" after the stimulus"
    }

    test("a window passes once the record covering each never player's marker was judged without its fact") {
        val window = window(listOf(Check(steve, chat("Bank: 1"))), nevers = listOf(Check(alex, anyChat())))

        window.perceived(steve, said(6, "Bank: 1")) shouldBe Held(setOf(alex))
        window.confirm(mapOf(alex to 7)) shouldBe Held(setOf(alex))
        window.perceived(alex, perception(6)) shouldBe Held(setOf(alex))
        window.perceived(alex, perception(7)) shouldBe Passed
    }

    test("a never player whose covering record was judged already passes as its marker is answered") {
        val window = window(listOf(Check(steve, chat("Bank: 1"))), nevers = listOf(Check(alex, anyChat())))

        window.perceived(alex, perception(6)) shouldBe Open
        window.perceived(steve, said(6, "Bank: 1")) shouldBe Held(setOf(alex))
        window.confirm(mapOf(alex to 6)) shouldBe Passed
    }

    test("a window whose never player's covering record never arrived fails at its timeout, naming the player") {
        val window = window(listOf(Check(steve, chat("Bank: 1"))), nevers = listOf(Check(alex, anyChat())))

        window.perceived(steve, said(6, "Bank: 1"))
        window.confirm(mapOf(alex to 7))

        window.timedOut(1.seconds).report shouldContain "gv-2's records up to its marker did not arrive within 1s"
    }

    test("eventually fails on a leak a never player shows only after the positive checks held") {
        val game = StandInGame(count = 2)
        val (member, outsider) = game.players

        val missed =
            game.attempt.outcome {
                probe.chat(member, "Bank: 1")
                game.perceive(member) { said(it, "Bank: 1") }
                game.late[outsider] = { said(it, "Bank: 1") }
                eventually(5.seconds) {
                    member sees chat("Bank: 1")
                    outsider.never sees anyChat()
                }
            }

        missed.shouldBeInstanceOf<WindowMissed>().report shouldContain "gv-2 saw chat \"Bank: 1\" after the stimulus"
    }

    test("records up to the anchor do not count, for a positive check or a never check") {
        val window = window(listOf(Check(steve, held("stick"))), nevers = listOf(Check(steve, chat("Hello"))))
        val holding = perception(5).copy(items = listOf(item("hotbar", 0, true, "minecraft:stick", 1)))

        window.perceived(steve, said(5, "Hello")) shouldBe Open
        window.perceived(steve, holding) shouldBe Open
        window.perceived(steve, holding.copy(sequence = 6)) shouldBe Held(setOf(steve))
    }

    test("a chat line that arrived up to the anchor does not count while a later record still draws it") {
        val window = window(listOf(Check(steve, chat("Hello"))))

        window.perceived(steve, said(4, "Hello")) shouldBe Open
        window.perceived(steve, said(4, "Hello").copy(sequence = 8)) shouldBe Open
        window.perceived(steve, said(9, "Hello")) shouldBe Passed
    }

    test("each player's records count against that player's own anchor") {
        val window =
            window(
                listOf(Check(steve, chat("Hi")), Check(alex, chat("Hi"))),
                anchors = mapOf(steve to 5, alex to 40),
            )

        window.perceived(steve, said(6, "Hi")) shouldBe Open
        window.perceived(alex, said(39, "Hi")) shouldBe Open
        window.perceived(alex, said(41, "Hi")) shouldBe Passed
    }

    test("a chat line that arrived but is not drawn legibly, or holds other text, does not pass") {
        val window = window(listOf(Check(steve, chat("Hello"))))

        val elsewhere = perception(6).copy(texts = listOf(text("actionbar", "Hello")), chat = listOf(chatLine(6, "Hello")))

        window.perceived(steve, elsewhere) shouldBe Open
        window.perceived(steve, said(7, "Goodbye")) shouldBe Open
    }

    test("a fact about a change compares with the record that stood at the anchor") {
        val window = window(listOf(Check(steve, camera.rose())))

        window.perceived(steve, perception(2).copy(camera = camera(y = 100.0))) shouldBe Open
        window.perceived(steve, perception(5).copy(camera = camera(y = 101.62))) shouldBe Open
        window.perceived(steve, perception(6).copy(camera = camera(y = 101.62))) shouldBe Open
        window.perceived(steve, perception(7).copy(camera = camera(y = 102.1))) shouldBe Passed
    }

    test("a decided window stays decided") {
        val window = window(listOf(Check(steve, chat("Hello"))), nevers = listOf(Check(steve, chat("Bye"))))

        window.perceived(steve, said(6, "Hello")) shouldBe Held(setOf(steve))
        window.confirm(mapOf(steve to 6)) shouldBe Passed
        window.perceived(steve, said(7, "Bye")) shouldBe Passed
    }

    test("a window of only never checks is refused, since it could never pass on what happened") {
        val refusal = shouldThrow<RequirementRefused> { window(listOf(), nevers = listOf(Check(alex, anyChat()))) }

        refusal.message shouldContain "positive check"
    }

    test("eventually before any stimulus is refused, as it has nothing to count from") {
        val refused = StandInGame().attempt.outcome { eventually(1.seconds) { player sees chat("Hello") } }

        refused.shouldBeInstanceOf<RequirementRefused>().message shouldContain "needs a stimulus before it"
    }
}
