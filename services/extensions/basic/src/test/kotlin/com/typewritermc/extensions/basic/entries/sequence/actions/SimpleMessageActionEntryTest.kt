package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.links
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.nulls.shouldNotBeNull

/** A simple message action sends its message to the player the chain runs for and goes on through its links. */
val SimpleMessageActionEntryTest by testSuite {
    val basic = FixtureCatalog(listOf(SimpleMessageActionEntryDefinition), listOf(SimpleMessageActionEntryNativeBindingFactory))

    test("a simple message action sends its message to the chain's player and fires its links") {
        val alex = protagonist("alex")
        val players = LivePlayers(alex)
        val action =
            PublishedResource(
                ChainRun.ACTION,
                SimpleMessageActionEntryDefinition.id.use(),
                SimpleMessageActionEntry(
                    Ref(ResourceId("sequence")),
                    ChainRun.ACTION,
                    GraphPlacement(),
                    links(listOf("next")),
                    Var.Value("Welcome"),
                ),
            )

        ChainRun(action, listOf("next"), basic, players, TriggeredSimpleMessageActionEntry_sendHandler()).use {
            it.run() shouldContainExactly
                listOf("next")
        }

        players.live(alex).shouldNotBeNull().lines shouldContainExactly listOf("Welcome")
    }
}
