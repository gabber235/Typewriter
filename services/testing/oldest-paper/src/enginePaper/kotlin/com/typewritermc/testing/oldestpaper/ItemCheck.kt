package com.typewritermc.testing.oldestpaper

import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.paper.item.CopiedItem
import com.typewritermc.engine.paper.item.MadeStack
import com.typewritermc.engine.paper.item.PaperItems
import org.bukkit.Registry
import org.bukkit.inventory.ItemStack
import org.bukkit.inventory.ItemType

/** One check called [name]: a step for each item it looks at, which gives what is wrong with that item, or null. */
internal class ItemCheck(
    val name: String,
    val steps: Sequence<String?>,
)

/** What the engine's own [items] must do on this server, with the codecs of the game that runs. */
internal fun itemChecks(items: PaperItems): List<ItemCheck> =
    listOf(
        ItemCheck(
            "every item type of the server is the same item with its defaults written out",
            Registry.ITEM
                .asSequence()
                .filter { it != ItemType.AIR }
                .map { type -> problem(type.key.asString()) { items.writtenOut(type) } },
        ),
    ) +
        KEPT_ITEMS.map { (name, item) -> ItemCheck("$name comes back unchanged", sequence { yield(problem(name) { items.kept(item) }) }) } +
        REFUSED_ITEMS.map { (name, refused) ->
            ItemCheck("$name is refused with the reason", sequence { yield(problem(name) { items.refused(refused) }) })
        }

/** What [look] finds wrong with [subject]. A class or method this release lacks fails its own check, not the whole run. */
private fun problem(
    subject: String,
    look: () -> String?,
): String? = runCatching(look).getOrElse { it.toString() }?.let { "$subject: $it" }

private fun PaperItems.writtenOut(type: ItemType): String? {
    val stack = type.createItemStack()
    return when (val copied = copyWithDefaults(stack)) {
        is CopiedItem.Refused -> copied.problems.said()
        is CopiedItem.Exact -> made(copied.item) { if (it == stack) null else "it became $it" }
    }
}

private fun PaperItems.kept(item: MinecraftItem): String? =
    made(item) { stack ->
        when (val copied = copy(stack)) {
            is CopiedItem.Refused -> copied.problems.said()
            is CopiedItem.Exact -> if (copied.item == item) null else "it became ${copied.item}"
        }
    }

private fun PaperItems.refused(refused: RefusedItem): String? =
    when (val made = stack(refused.item)) {
        is MadeStack.Exact -> {
            "the server made ${made.stack}"
        }

        is MadeStack.Refused -> {
            val said = made.problems.said()
            if (refused.name in said) null else "the refusal does not name ${refused.name}: $said"
        }
    }

private fun PaperItems.made(
    item: Item,
    look: (ItemStack) -> String?,
): String? =
    when (val made = stack(item)) {
        is MadeStack.Exact -> look(made.stack)
        is MadeStack.Refused -> made.problems.said()
    }

private fun List<ItemMismatch>.said(): String = joinToString { (path, reason) -> (path + reason).joinToString(" > ") }
