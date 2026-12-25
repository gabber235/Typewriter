package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.Changing
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.random
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.Var
import com.typewritermc.formula.stdlib.RandomFormulas.anyWeighted
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlin.random.Random

/** Goes on through [amount] of its [links], picked by chance one after another. */
@TypewriterType(id = "01a2aa0c-2079-776f-9b6c-50c6a7b2b684")
@TypewriterDisplay(
    name = "Random Gate",
    description =
        "Continues through links picked by chance, one after another. For each pick, a link with weight 2 has twice the " +
            "chance of one with weight 1, and one with weight 0 has none. Distinct picks each link at most once, so the " +
            "next pick is among the links that are left. Repeated can pick the same link again.",
    icon = "mdi:clover",
    color = Color.Hex.PINK,
)
class RandomGateEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    val links: List<WeightedLink>,
    val draw: LinkDraw = LinkDraw.Distinct,
    val amount: Var<Int, InteractionContext> = Var.Value(1),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = emptySet(),
) : Changing

/** One link of a random gate. Its chance in one pick is its [weight] out of that of all links that can still be picked. */
@TypewriterType(id = "01a20277-8bab-7485-b441-9f09dd15dd3e")
data class WeightedLink(
    val link: Ref<SequenceTriggers.Entry, SequenceEntry>,
    val weight: Int = 1,
)

/** Whether a gate that picks several links can pick one of them again. */
@TypewriterType(id = "01a2aa0c-2079-7dd4-8f96-a2bf5a350b84")
enum class LinkDraw { Distinct, Repeated }

/**
 * Picks the links of this step and goes on through them once its changes are made. With nothing left to pick, such as
 * when every weight is 0, the changes are still made and the chain ends.
 */
@Rule
suspend fun Triggered<RandomGateEntry>.pickLinks() {
    val links = links().map { WeightedLink(it.link(), it.weight()) }
    complete(links.picked(draw(), amount(), random()))
}

private fun List<WeightedLink>.picked(
    draw: LinkDraw,
    amount: Int,
    random: Random,
): List<Ref<SequenceTriggers.Entry, SequenceEntry>> {
    val left = toMutableList()
    return buildList {
        while (size < amount) {
            val picked = left.anyWeighted({ it.weight }, random)?.link ?: break
            add(picked)
            if (draw == LinkDraw.Distinct) left.removeAll { it.link == picked }
        }
    }
}
