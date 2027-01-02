package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.engine.events.Changing
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.leadsOn
import com.typewritermc.engine.events.random
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.expression.shortcuts.plus
import com.typewritermc.expression.size
import com.typewritermc.expression.toText
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.formula.stdlib.RandomFormulas.anyWeighted
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.about
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.summary
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.random.Random

/**
 * Goes on through [amount] of its [links], picked by chance one after another. A repeated draw picks at most
 * [MAX_REPEATED_PICKS].
 */
@TypewriterType(id = "01a2aa0c-2079-776f-9b6c-50c6a7b2b684")
@TypewriterDisplay(
    name = "Random Gate",
    description =
        "Continues through links picked by chance, one after another. For each pick, a link with weight 2 has twice the " +
            "chance of one with weight 1, and one with weight 0 has none. Distinct picks each link at most once, so the " +
            "next pick is among the links that are left. Repeated can pick the same link again, and stops after " +
            "$MAX_REPEATED_PICKS picks when the amount is higher. The changes are made once, however many links are picked. " +
            "A link whose condition is not met is never picked.",
    icon = "mdi:clover",
    color = Color.Hex.PINK,
)
class RandomGateEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    val links: List<WeightedLink>,
    val draw: LinkDraw = LinkDraw.Distinct,
    val amount: Var<Int, InteractionContext> = Var.Value(1),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : Triggerable,
    Changing

/** One link of a random gate. Its chance in one pick is its [weight] out of that of all links that can still be picked. */
@TypewriterType(id = "01a20277-8bab-7485-b441-9f09dd15dd3e")
data class WeightedLink(
    val link: Link,
    val weight: Int = 1,
)

/** Whether a gate that picks several links can pick one of them again. */
@TypewriterType(id = "01a2aa0c-2079-7dd4-8f96-a2bf5a350b84")
enum class LinkDraw { Distinct, Repeated }

/**
 * The most links one repeated draw picks. Each pick starts a chain, so this bounds the work when a formula gives a
 * runaway amount.
 */
const val MAX_REPEATED_PICKS = 512

/**
 * Makes the changes of this step, then picks among the links whose condition is met and goes on through those. With
 * nothing left to pick, such as when every weight is 0, the changes are still made and the chain ends.
 */
@Rule
suspend fun Triggered<RandomGateEntry>.pickLinks() {
    val weighted = links().associateBy { it.link }
    val draw = draw()
    val amount = amount()
    complete(weighted.keys) { possible -> possible.map { it to weighted.getValue(it).weight() }.picked(draw, amount, random()) }
}

private fun <T> List<Pair<T, Int>>.picked(
    draw: LinkDraw,
    amount: Int,
    random: Random,
): List<T> {
    val picks = if (draw == LinkDraw.Repeated) amount.coerceAtMost(MAX_REPEATED_PICKS) else amount
    val left = toMutableList()
    return buildList {
        while (size < picks) {
            val picked = left.anyWeighted({ (_, weight) -> weight }, random) ?: break
            add(picked.first)
            if (draw == LinkDraw.Distinct) left.remove(picked)
        }
    }
}

object RandomGateInspector : Authoring {
    val steps =
        RandomGateEntryDefinition.entryInspector {
            EntrySteps.own {
                links {
                    label("One of")
                    leadsOn()
                }
            }
        }
}

object RandomGateEntryAbout : Authoring {
    val about = RandomGateEntryDefinition.about { summary(expressions.links.size.toText() + " ways on") }
}
