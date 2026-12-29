package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.links
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder

/** A simple action does nothing of its own and goes on through its links. */
val SimpleActionEntryTest by testSuite {
    val basic = FixtureCatalog(listOf(SimpleActionEntryDefinition), listOf(SimpleActionEntryNativeBindingFactory))

    test("a simple action fires all its links") {
        val steps = listOf("a", "b", "c")
        val action =
            PublishedResource(
                ChainRun.ACTION,
                SimpleActionEntryDefinition.id.use(),
                SimpleActionEntry(Ref(ResourceId("sequence")), ChainRun.ACTION, GraphPlacement(), triggers = links(steps)),
            )

        ChainRun(action, steps, basic, TriggeredSimpleActionEntry_proceedHandler()).use { it.run() shouldContainExactlyInAnyOrder steps }
    }
}
