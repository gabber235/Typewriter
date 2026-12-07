package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import java.util.Optional

val SourceWaitsTest by testSuite {
    val seconds = 1_000_000_000L
    val tickSource = SourceWaits.Open("TickSource", "Tick", listOf("every 1 tick", "every 20 ticks"))
    val chatSource = SourceWaits.Open("ChatSource", "PlayerChat", listOf("alex"))

    test("a wait answers at once when no source of its event is open, though a source of another event is") {
        val waits = SourceWaits(ManualWatch())
        val answers = mutableListOf<Optional<String>>()
        waits.sources(listOf(chatSource), 20 * seconds)

        waits.await("Tick") { answers += Optional.ofNullable(it) }

        answers shouldContainExactly listOf(Optional.empty())
    }

    test("a wait answers once the last source of its event closes") {
        val waits = SourceWaits(ManualWatch())
        val answers = mutableListOf<Optional<String>>()
        waits.sources(listOf(tickSource, chatSource), 20 * seconds)
        waits.await("Tick") { answers += Optional.ofNullable(it) }
        answers.shouldBeEmpty()

        waits.sources(listOf(chatSource), 20 * seconds)

        answers shouldContainExactly listOf(Optional.empty())
    }

    test("a wait still open at the limit the engine gave fails, naming each open source of its event and the keys it serves") {
        val watch = ManualWatch()
        val waits = SourceWaits(watch)
        val answers = mutableListOf<Optional<String>>()
        waits.sources(listOf(tickSource, chatSource), 20 * seconds)
        waits.await("Tick") { answers += Optional.ofNullable(it) }

        watch.advance(20 * seconds - 1)
        answers.shouldBeEmpty()
        watch.advance(1)

        answers.size shouldBe 1
        val report = answers.single().get()
        report shouldContain "TickSource"
        report shouldContain "every 1 tick"
        report shouldContain "every 20 ticks"
        report shouldContain "20 s"
        waits.sources(listOf(chatSource), 20 * seconds)
        answers.size shouldBe 1
    }
}
