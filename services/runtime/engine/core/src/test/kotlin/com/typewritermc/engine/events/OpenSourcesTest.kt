package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.events.EventKey
import com.typewritermc.events.deny
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly

/** What the engine says of its open sources follows the sources themselves. */
val OpenSourcesTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    test("the engine lists an open source with the event it produces and each key it serves, and no longer once it closed") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> deny(reason("guarded")) }).use { events ->
            // The harness holds alex from the start, so the source is open for alex before anything else happens.
            events.openSources.open.value shouldContainExactly
                listOf(OpenSource(pokes::class.java.name, Poke::class.java.name, listOf(EventKey(alex, Unit))))

            events.join(sam)

            events.openSources.open.value shouldContainExactly
                listOf(OpenSource(pokes::class.java.name, Poke::class.java.name, listOf(EventKey(alex, Unit), EventKey(sam, Unit))))

            events.leave(alex)
            events.leave(sam)
            events.afterGrace()

            events.openSources.open.value
                .shouldBeEmpty()
        }
    }
}
