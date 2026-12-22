package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.ChainKit
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.subjectOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.CompletableDeferred
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.milliseconds

/**
 * A chain runs at the end of the tick it was started in, never inside the platform event that started it, and until it
 * runs it is work of its subject, so a drain waits for it.
 */
val ChainsTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    test("a chain started in a tick runs only once that tick ends, and is its subject's work until then") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            kit.chains.start(alex, "greet") { ran += "greet" }
            kit.settled()

            ran.shouldBeEmpty()
            kit.parked(subjectOf(alex)) shouldContainExactly listOf("greet")
            kit.tickEnds()
            kit.settled()

            ran shouldContainExactly listOf("greet")
            kit.parked(subjectOf(alex)).shouldBeEmpty()
        }
    }

    test("a chain a chain starts runs at the next tick end, so a chain that starts itself runs one hop per tick") {
        ChainKit().use { kit ->
            val hops = CopyOnWriteArrayList<Int>()

            fun hop(count: Int) {
                kit.chains.start(alex, "loop") {
                    hops += count
                    hop(count + 1)
                }
            }
            hop(1)

            repeat(3) {
                kit.tickEnds()
                kit.settled()
            }

            hops shouldContainExactly listOf(1, 2, 3)
            kit.parked(subjectOf(alex)) shouldContainExactly listOf("loop")
        }
    }

    test("equal starts parked in one tick run once, other starts each run") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            repeat(3) { kit.chains.start(alex, "click", key = "click alex") { ran += "click" } }
            kit.chains.start(alex, "other") { ran += "other" }

            kit.tickEnds()
            kit.settled()

            ran.sorted() shouldContainExactly listOf("click", "other")
        }
    }

    test("a chain with no subject or an engine subject is work of every player") {
        ChainKit().use { kit ->
            kit.chains.start(null, "tick") {}
            kit.chains.start(Engine(EngineId("paper-1")), "engine") {}

            kit.parked(subjectOf(alex)) shouldContainExactlyInAnyOrder listOf("tick", "engine")
            kit.parked(subjectOf(sam)) shouldContainExactlyInAnyOrder listOf("tick", "engine")
        }
    }

    test("a chain stuck in one tick leaves the chains of later ticks to run") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            val stuck = CompletableDeferred<Unit>()
            val started = CompletableDeferred<Unit>()
            kit.chains.start(alex, "slow") {
                started.complete(Unit)
                stuck.await()
            }
            kit.tickEnds()
            started.await()

            val quick = CompletableDeferred<Unit>()
            kit.chains.start(sam, "quick") {
                ran += "quick"
                quick.complete(Unit)
            }
            kit.tickEnds()
            quick.await()
            stuck.complete(Unit)

            ran shouldContainExactly listOf("quick")
        }
    }

    test("a chain waiting for cold data keeps its subject busy until it finishes") {
        ChainKit().use { kit ->
            val resumed = CompletableDeferred<Unit>()
            val started = CompletableDeferred<Unit>()
            kit.chains.start(alex, "cold read") {
                started.complete(Unit)
                resumed.await()
            }
            kit.tickEnds()
            started.await()
            try {
                shouldThrow<IllegalStateException> {
                    kit.runtime.awaitIdle(setOf(subjectOf(alex)), 25.milliseconds)
                }.message.orEmpty() shouldContain "running chain cold read"
            } finally {
                resumed.complete(Unit)
            }
            kit.settled()
        }
    }

    test("a chain that fails ends alone, and the chains beside it run") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            kit.chains.start(alex, "broken") { error("broken chain") }
            kit.chains.start(sam, "fine") { ran += "fine" }

            kit.tickEnds()
            kit.settled()
            kit.chains.start(alex, "after") { ran += "after" }
            kit.tickEnds()
            kit.settled()

            ran shouldContainExactly listOf("fine", "after")
        }
    }

    test("a chain started once the engine closed its chains never runs and is no subject's work") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            kit.chains.close()
            kit.chains.start(alex, "late") { ran += "late" }
            kit.tickEnds()

            kit.work.items.shouldBeEmpty()
            ran.shouldBeEmpty()
        }
    }

    test("an engine without ticks starts each chain at once") {
        ChainKit(ticked = false).use { kit ->
            val ran = CompletableDeferred<Unit>()
            kit.chains.start(alex, "greet") { ran.complete(Unit) }

            ran.await()
            kit.settled()
            kit.parked(subjectOf(alex)).shouldBeEmpty()
        }
    }

    test("work before the start that fails reports it and still lets the parked chains start") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            kit.chains.beforeStart { error("broken writer") }
            kit.chains.start(null, "waiting") { ran += "waiting" }

            shouldThrow<IllegalStateException> { kit.tickEnds() }
            kit.settled()

            ran.toList() shouldBe listOf("waiting")
        }
    }
}
