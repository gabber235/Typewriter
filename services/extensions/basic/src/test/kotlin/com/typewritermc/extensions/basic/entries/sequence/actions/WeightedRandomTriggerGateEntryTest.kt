package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe

/** A weighted gate goes on through links drawn by their weights, as the legacy weighted random trigger gate did. */
val WeightedRandomTriggerGateEntryTest by testSuite {
    val basic =
        FixtureCatalog(
            listOf(WeightedRandomTriggerGateEntryDefinition, WeightedLinkDefinition),
            listOf(WeightedRandomTriggerGateEntryNativeBindingFactory, WeightedLinkNativeBindingFactory),
        )

    test("a weighted gate never fires a zero weight link") {
        val weights = mapOf("never" to 0, "common" to 5, "rare" to 1)
        val links = weights.map { (step, weight) -> WeightedLink(Ref(ResourceId(step)), weight) }
        val gate =
            PublishedResource(
                ChainRun.ACTION,
                WeightedRandomTriggerGateEntryDefinition.id.use(),
                WeightedRandomTriggerGateEntry(Ref(ResourceId("sequence")), ChainRun.ACTION, GraphPlacement(), links, Var.Value(3)),
            )

        ChainRun(gate, weights.keys.toList(), basic, TriggeredWeightedRandomTriggerGateEntry_pickWeightedHandler()).use { chains ->
            repeat(50) {
                val reached = chains.run()

                reached.size shouldBe 3
                reached shouldNotContain "never"
            }
        }
    }

    test("a weighted gate whose only weighted link sits among zero weights fires that link") {
        val weights = mapOf("first" to 0, "chosen" to 2, "last" to 0)
        val links = weights.map { (step, weight) -> WeightedLink(Ref(ResourceId(step)), weight) }
        val gate =
            PublishedResource(
                ChainRun.ACTION,
                WeightedRandomTriggerGateEntryDefinition.id.use(),
                WeightedRandomTriggerGateEntry(Ref(ResourceId("sequence")), ChainRun.ACTION, GraphPlacement(), links, Var.Value(1)),
            )

        ChainRun(gate, weights.keys.toList(), basic, TriggeredWeightedRandomTriggerGateEntry_pickWeightedHandler()).use {
            it.run() shouldContainExactly
                listOf("chosen")
        }
    }

    test("a weighted gate draws with replacement, so one weighted link fires once per draw") {
        val gate =
            PublishedResource(
                ChainRun.ACTION,
                WeightedRandomTriggerGateEntryDefinition.id.use(),
                WeightedRandomTriggerGateEntry(
                    Ref(ResourceId("sequence")),
                    ChainRun.ACTION,
                    GraphPlacement(),
                    listOf(WeightedLink(Ref(ResourceId("loot")))),
                    Var.Value(3),
                ),
            )

        ChainRun(gate, listOf("loot"), basic, TriggeredWeightedRandomTriggerGateEntry_pickWeightedHandler()).use {
            it.run() shouldContainExactly
                listOf("loot", "loot", "loot")
        }
    }
}
