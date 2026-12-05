package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.ChainKit
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.subjectOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.work.WorkKind
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import java.util.concurrent.CopyOnWriteArrayList

/**
 * A chain parked until its engine kind's tick ends is unfinished work: it holds no tick, since the tick is what it waits
 * for, yet its subject is not quiet until it ran, so a stepped game test never judges a reaction half done.
 */
val ChainsTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    test("a parked chain holds no tick, and runs when the tick ends with no moment its subject is quiet") {
        ChainKit().use { kit ->
            val ran = CompletableDeferred<Unit>()
            kit.chains.start(alex, "greet") { ran.complete(Unit) }

            kit.open(subjectOf(alex)) shouldContainExactly listOf(WorkKind.Parked)
            kit.tickEnds()
            ran.await()
            kit.settled()

            kit.open(subjectOf(alex)).shouldBeEmpty()
            kit.history(subjectOf(alex)).dropLast(1) shouldNotContain 0
            kit.history(subjectOf(alex)).last() shouldBe 0
        }
    }

    test("a chain started by a chain keeps its subject not quiet until both ran") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            kit.chains.start(alex, "first") {
                ran += "first"
                kit.chains.start(alex, "second") { ran += "second" }
            }

            kit.tickEnds()
            kit.settled()
            ran shouldContainExactly listOf("first")
            kit.open(subjectOf(alex)) shouldContainExactly listOf(WorkKind.Parked)
            kit.tickEnds()
            kit.settled()

            ran shouldContainExactly listOf("first", "second")
            kit.history(subjectOf(alex)).dropLast(1) shouldNotContain 0
            kit.history(subjectOf(alex)).last() shouldBe 0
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

    test("a wipe drops the subject's parked starts and leaves other subjects' chains") {
        ChainKit().use { kit ->
            val ran = CopyOnWriteArrayList<String>()
            kit.chains.start(alex, "alex") { ran += "alex" }
            kit.chains.start(sam, "sam") { ran += "sam" }

            kit.chains.wipe(subjectOf(alex))
            kit.open(subjectOf(alex)).shouldBeEmpty()
            kit.tickEnds()
            kit.settled()

            ran shouldContainExactly listOf("sam")
        }
    }

    test("a chain with no subject or an engine subject is work of every player") {
        ChainKit().use { kit ->
            kit.chains.start(null, "tick") {}
            kit.chains.start(Engine(EngineId("paper-1")), "engine") {}

            kit.open(subjectOf(alex)) shouldContainExactly listOf(WorkKind.Parked, WorkKind.Parked)
            kit.open(subjectOf(sam)) shouldContainExactly listOf(WorkKind.Parked, WorkKind.Parked)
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

    test("an engine without ticks starts each chain at once") {
        ChainKit(ticked = false).use { kit ->
            val ran = CompletableDeferred<Unit>()
            kit.chains.start(alex, "greet") { ran.complete(Unit) }

            ran.await()
            kit.settled()
            kit.open(subjectOf(alex)).shouldBeEmpty()
        }
    }
}
