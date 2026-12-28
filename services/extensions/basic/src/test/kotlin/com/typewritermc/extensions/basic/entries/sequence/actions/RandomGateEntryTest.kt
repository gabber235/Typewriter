package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.ChainRun
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.links
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Event
import com.typewritermc.formula.Var
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldBeIn
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.collections.shouldNotContainDuplicates
import kotlinx.coroutines.withContext

/** A random gate goes on through links picked by chance, each at most once or with one picked again. */
val RandomGateEntryTest by testSuite {
    val basic =
        FixtureCatalog(
            listOf(RandomGateEntryDefinition, WeightedLinkDefinition, LinkDrawDefinition),
            listOf(RandomGateEntryNativeBindingFactory, WeightedLinkNativeBindingFactory, LinkDrawNativeBindingFactory),
        )
    val change = Changes("gate", "changes", emptyMap())

    fun gate(
        links: List<WeightedLink>,
        draw: LinkDraw,
        amount: Int,
        changes: Changes = Changes.NONE,
        refused: List<String> = emptyList(),
    ) = PublishedResource(
        ChainRun.ACTION,
        RandomGateEntryDefinition.id.use(),
        RandomGateEntry(
            Ref(ResourceId("sequence")),
            ChainRun.ACTION,
            GraphPlacement(),
            links = links,
            draw = draw,
            amount = Var.Value(amount),
            changes = Var.Value(changes),
            refused = links(refused),
        ),
    )

    /** A link to each of these steps with its weight. */
    fun weighted(vararg links: Pair<String, Int>) = links.map { (step, weight) -> WeightedLink(link(step), weight) }

    fun chains(
        gate: PublishedResource,
        vararg steps: String,
        stored: Decided = Decided(Committed),
    ) = ChainRun(gate, steps.toList(), basic, stored.around(TriggeredRandomGateEntry_pickLinksHandler()))

    test("a distinct draw picks as many links as asked, each once") {
        val steps = arrayOf("a", "b", "c", "d")
        chains(gate(steps.map { WeightedLink(link(it)) }, LinkDraw.Distinct, amount = 2), *steps).use { chains ->
            repeat(20) {
                val reached = chains.run()

                reached shouldHaveSize 2
                reached.shouldNotContainDuplicates()
                reached.forEach { it shouldBeIn steps.toList() }
            }
        }
    }

    test("a distinct draw picks every link it can once when asked for more, and two links to one entry are two") {
        val links = weighted("a" to 1, "b" to 5, "a" to 2, "never" to 0)
        chains(gate(links, LinkDraw.Distinct, amount = 9), "a", "b", "never").use {
            it.run() shouldContainExactlyInAnyOrder listOf("a", "a", "b")
        }
    }

    test("a link whose condition is not met is left out before the draw, whatever its weight") {
        val links = listOf(WeightedLink(link("closed", Var.Value(false)), 1_000_000), WeightedLink(link("open")))
        for (draw in LinkDraw.entries) {
            chains(gate(links, draw, amount = 1), "closed", "open").use { it.run() shouldContainExactly listOf("open") }
        }
    }

    test("a repeated draw starts a link once for every time it is picked") {
        chains(gate(weighted("loot" to 1), LinkDraw.Repeated, amount = 3), "loot").use {
            it.run() shouldContainExactly listOf("loot", "loot", "loot")
        }
    }

    test("a repeated draw never picks a link without weight") {
        val links = weighted("never" to 0, "common" to 5, "less than never" to -2, "rare" to 1)
        chains(gate(links, LinkDraw.Repeated, amount = 3), "never", "common", "less than never", "rare").use { chains ->
            repeat(20) {
                val reached = chains.run()

                reached shouldHaveSize 3
                reached shouldNotContain "never"
                reached shouldNotContain "less than never"
            }
        }
    }

    test("a repeated draw asked for more than its limit picks up to the limit, and is paid once") {
        for (amount in listOf(MAX_REPEATED_PICKS, MAX_REPEATED_PICKS + 1, Int.MAX_VALUE)) {
            val stored = Decided(Committed)
            chains(gate(weighted("loot" to 1), LinkDraw.Repeated, amount, change), "loot", stored = stored).use {
                it.run() shouldHaveSize MAX_REPEATED_PICKS
            }
            stored.writes shouldContainExactly listOf(change)
        }
    }

    test("a distinct draw picks all its links, also when they are more than a repeated draw may pick") {
        val steps = List(MAX_REPEATED_PICKS + 1) { "step $it" }
        chains(gate(steps.map { WeightedLink(link(it)) }, LinkDraw.Distinct, amount = steps.size), *steps.toTypedArray()).use {
            it.run() shouldContainExactlyInAnyOrder steps
        }
    }

    test("a gate with nothing to pick still makes its changes and ends the chain") {
        for (draw in LinkDraw.entries) {
            for ((weight, amount) in listOf(0 to 2, 1 to 0, 1 to -1)) {
                val stored = Decided(Committed)
                chains(gate(weighted("a" to weight), draw, amount, change), "a", stored = stored).use {
                    it.run().shouldBeEmpty()
                }
                stored.writes shouldContainExactly listOf(change)
            }
        }
    }

    test("a gate whose changes are refused goes on through its refused links alone") {
        for (amount in listOf(2, MAX_REPEATED_PICKS + 1)) {
            val gate = gate(weighted("a" to 1), LinkDraw.Repeated, amount, change, refused = listOf("too poor"))
            chains(gate, "a", "too poor", stored = Decided(Refused("Insufficient funds"))).use {
                it.run() shouldContainExactly listOf("too poor")
            }
        }
    }
}

/** Stands in for the engine's stored data, which needs a realm: every write a step makes gets [decision]. */
private class Decided(
    private val decision: Decision,
) : Submissions {
    val writes = mutableListOf<Write>()

    override suspend fun submit(write: Write): Attempt = decision.also { writes += write }

    override suspend fun submit(write: GuardedWrite): Decision = decision

    fun <E : Event> around(plan: AfterHandler<E>): AfterHandler<E> =
        object : AfterHandler<E> by plan {
            override suspend fun run(
                event: E,
                values: List<Any?>,
            ) = withContext(this@Decided) { plan.run(event, values) }
        }
}
