package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

/**
 * Every item type [engine] has, with what a new item of it has by itself. Most of that is the same for nearly every item,
 * so [shared] holds it once and [items] only how each type differs. Read it with [facts], and make it with [reportedBy].
 */
@TypewriterType(id = ITEM_REPORT_TYPE_ID)
data class ItemReport(
    @Key override val engine: Engine,
    val shared: ItemDefaults,
    val items: Map<ItemType, ItemDifference>,
) : ServerReport

/** How one item type differs from what most have: what it has besides or instead, and what it [lacks]. */
@TypewriterType(id = ITEM_DIFFERENCE_TYPE_ID)
data class ItemDifference(
    val components: Set<ItemComponent>,
    val unread: Set<ComponentType>,
    val lacks: Set<ComponentType>,
)

/** What a server says of one item type: how many fit in one stack, or null when that could not be read, and its defaults. */
@TypewriterType(id = ITEM_FACTS_TYPE_ID)
data class ItemFacts(
    val maxStack: Int?,
    val components: Set<ItemComponent>,
    val unread: Set<ComponentType>,
)

internal fun ItemDefaults.toFacts(): ItemFacts =
    ItemFacts(components.firstNotNullOfOrNull { it as? MaxStackSize }?.amount, components, unread)

/** What this report says of each item type. */
fun ItemReport.facts(): Map<ItemType, ItemDefaults> =
    items.mapValues { (_, own) ->
        val replaced = own.lacks + own.unread + own.components.types()
        ItemDefaults(
            components = shared.components.filterTo(LinkedHashSet()) { it.address().type !in replaced } + own.components,
            unread = shared.unread - replaced + own.unread,
        )
    }

/** The report in which [engine] says this of each of its item types. */
fun Map<ItemType, ItemDefaults>.reportedBy(engine: Engine): ItemReport {
    // Two values of one component cannot both be on more than half of the items, so each type is shared at most once.
    val shared = ItemDefaults(onMost { it.components }, onMost { it.unread })
    val sharedTypes = shared.types()
    return ItemReport(
        engine = engine,
        shared = shared,
        items =
            entries.sortedBy { (type, _) -> type.key }.associate { (type, facts) ->
                type to
                    ItemDifference(
                        components = facts.components - shared.components,
                        unread = facts.unread - shared.unread,
                        lacks = sharedTypes - facts.types(),
                    )
            },
    )
}

private fun <T> Map<ItemType, ItemDefaults>.onMost(part: (ItemDefaults) -> Set<T>): Set<T> {
    val half = size / 2
    return values
        .flatMap(part)
        .groupingBy { it }
        .eachCount()
        .filterValues { it > half }
        .keys
}

private fun Set<ItemComponent>.types(): Set<ComponentType> = mapTo(LinkedHashSet()) { it.address().type }

private fun ItemDefaults.types(): Set<ComponentType> = components.types() + unread

@Transaction
context(tx: GuardedTransaction)
fun reportItems(
    report: ItemReport,
    run: String,
) {
    tx.replace(itemReport(report.engine), report, run)
}

const val ITEM_REPORT_TYPE_ID = "6c11d356247f43b98b197ed5d790e995"
const val ITEM_FACTS_TYPE_ID = "62a88ef57061449a9d8b6e2175b77c48"
const val ITEM_DIFFERENCE_TYPE_ID = "d4d23a8ace0947daaeb73dc19f724ad6"
