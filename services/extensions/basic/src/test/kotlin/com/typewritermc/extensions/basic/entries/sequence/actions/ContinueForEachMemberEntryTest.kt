package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.links
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder

/** What comes behind it runs once for each player of its list. */
val ContinueForEachMemberEntryTest by testSuite {
    test("the chain goes on for each player of the list, whoever it ran for before") {
        val (alex, steve, sam) = listOf("alex", "steve", "sam").map(::protagonist)
        val catalog =
            FixtureCatalog(
                listOf(ContinueForEachMemberEntryDefinition),
                listOf(ContinueForEachMemberEntryNativeBindingFactory),
                dynamics = listOf(ContinueForEachMemberChains),
            )
        val each =
            PublishedResource(
                ChainRun.ACTION,
                ContinueForEachMemberEntryDefinition.id.use(),
                ContinueForEachMemberEntry(
                    Ref(ResourceId("sequence")),
                    ChainRun.ACTION,
                    GraphPlacement(),
                    who = Var.Value(listOf(steve, sam)),
                    triggers = links(listOf("greet")),
                ),
            )
        val rule = TriggeredContinueForEachMemberEntry_goOnForEachHandler()
        ChainRun(each, listOf("greet"), catalog, rule, held = setOf(alex, steve, sam)).use {
            it.run(alex)
            it.runs shouldContainExactlyInAnyOrder listOf("greet" to steve, "greet" to sam)
        }
    }
}
