package com.typewritermc.playtest.requirements

import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Players
import com.typewritermc.playtest.WindowMissed
import com.typewritermc.playtest.WorkHung
import com.typewritermc.playtest.alongside
import com.typewritermc.playtest.backToBack
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.cueOnceOpen
import com.typewritermc.playtest.factLater
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import com.typewritermc.playtest.work
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.comparables.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.harness.v1.test_run.Demonstrates
import java.util.concurrent.atomic.AtomicReference
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

val WorkRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "ASYNC-1",
        "a chat line that counted work sends after 120 ms of wall clock shows within 4 ticks, as ticks wait for the work",
    ) {
        work(player, "Ledger lookup", millis = 120, then = "Ledger ready")

        within(4.ticks) { player sees chat("Ledger ready") }
    }

    requirement(
        "ASYNC-2",
        "work counted for a player who quit holds the ticks until its attempt releases it, so the window beside it counts exactly its ticks",
        players = Players.count(2),
    ) {
        val (leaver, stayer) = players
        leaver.quit()

        work(stayer, "Profile save", millis = 300, then = "Profile saved", countedFor = leaver)

        within(4.ticks) { stayer sees chat("Profile saved") }
    }

    requirement(
        "FACT-1",
        "ticks wait for a fact the attempt expects, so a change it causes outside Paper takes no ticks from the window after it",
    ) {
        // A fact is a name in the world: the player's own keeps this attempt apart from every other that runs meanwhile.
        val fact = "Ledger synced for ${player.name}"
        expectFact(fact)

        // Past the 1 s running work limit: an expected fact stands in for a change outside Paper, a stimulus.
        factLater(player, fact, millis = 1_500, then = "Ledger synced")

        within(4.ticks) { player sees chat("Ledger synced") }
    }

    requirement(
        "FACT-2",
        "a fact no plugin reports within 10 s fails the attempt as hung work naming the fact, a stimulus' limit",
        demonstrates = Demonstrates.FAILURE,
    ) {
        probe.chat(player, "Waiting")
        val fact = "Ledger synced for ${player.name}"
        expectFact(fact)

        val hung = shouldThrow<WorkHung> { within(4.ticks) { player sees chat("Ledger synced") } }

        hung.report shouldContain "\"expected fact $fact\""
        hung.report shouldContain "a stimulus's limit"
        // Reporting the fact ends the hung work, so the player comes back to the pool.
        factLater(player, fact, millis = 0, then = "Ledger synced")
    }

    requirement(
        "HUNG-1",
        "work still running 1 s after it began fails the attempt, naming the work, the player and its tick, and is never cancelled",
        demonstrates = Demonstrates.FAILURE,
    ) {
        val began = work(player, "Ledger lookup", millis = 1_500, then = "Ledger late")

        val hung = shouldThrow<WorkHung> { within(4.ticks) { player sees chat("Ledger late") } }

        hung.report shouldBe
            "${player.name}'s work \"Ledger lookup\" began after tick ${began.tick} and still ran 1 s later; it was not cancelled."
        // Hung work holds no tick, so a window this long outlasts the work's last half second.
        within(2_000.ticks) { player sees chat("Ledger late") }
    }

    alongside(
        "ALONGSIDE-1",
        "one attempt's slow work holds the ticks of the attempt beside it, whose window still counts exactly its ticks",
        Demonstrates.EDGE_CASE,
        busy = { otherWaits ->
            otherWaits.await()
            work(player, "Ledger lookup", millis = 300, then = "Ledger ready")

            within(4.ticks) { player sees chat("Ledger ready") }
        },
        other = { waiting ->
            val hello = probe.chat(player, "Hello")
            val opened = TimeSource.Monotonic.markNow()

            val missed = cueOnceOpen(waiting) { shouldThrow<WindowMissed> { within(20.ticks) { player sees chat("Goodbye") } } }

            opened.elapsedNow() shouldBeGreaterThan 300.milliseconds
            missed.report shouldContain
                "${player.name} did not see chat \"Goodbye\" within 20 ticks (ticks ${hello.tick + 1} to ${hello.tick + 20})"
            within(10.ticks) { player sees chat("Hello") }
        },
    )

    alongside(
        "ALONGSIDE-2",
        "hung work fails only its own attempt, while the attempt beside it keeps its verdicts",
        Demonstrates.FAILURE,
        busy = { otherWaits ->
            otherWaits.await()
            work(player, "Ledger lookup", millis = 1_500, then = "Ledger late")

            shouldThrow<WorkHung> { within(4.ticks) { player sees chat("Ledger late") } }
            within(2_000.ticks) { player sees chat("Ledger late") }
        },
        other = { waiting ->
            val hello = probe.chat(player, "Hello")
            val opened = TimeSource.Monotonic.markNow()

            val missed = cueOnceOpen(waiting) { shouldThrow<WindowMissed> { within(20.ticks) { player sees chat("Goodbye") } } }

            opened.elapsedNow() shouldBeGreaterThan 1.seconds
            missed.report shouldContain
                "${player.name} did not see chat \"Goodbye\" within 20 ticks (ticks ${hello.tick + 1} to ${hello.tick + 20})"
            within(10.ticks) { player sees chat("Hello") }
        },
    )

    val leakBegan = AtomicReference<TimeSource.Monotonic.ValueTimeMark>()
    backToBack(
        "LEAK-1",
        "hung work that ends after its attempt never reaches the next attempt on its player, who waits out of the pool until the work ends",
        demonstrates = Demonstrates.FAILURE,
        first = {
            leakBegan.set(TimeSource.Monotonic.markNow())
            work(player, "Ledger lookup", millis = 4_000, then = "Ledger late")

            shouldThrow<WorkHung> { within(4.ticks) { player sees chat("Ledger late") } }
        },
        then = {
            probe.chat(player, "Hello")

            within(400.ticks) {
                player sees chat("Hello")
                player.never sees chat("Ledger late")
            }
            // The window outlasted the work, so a line it sent in this attempt would have shown.
            leakBegan.get().elapsedNow() shouldBeGreaterThan 4.seconds
        },
    )
}
