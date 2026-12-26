package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.ComponentAddress
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.events.EnginePart
import org.bukkit.inventory.ItemStack

/**
 * How Paper makes the items and components an extension adds. An extension implements this once in its Paper source part:
 *
 * ```kotlin
 * class TicketAdapters(tickets: TicketPlugin) : ItemAdapters {
 *     override val items =
 *         listOf(StackAdapter(TicketItem::class.java, tickets::find) { tickets.stack(it.ticket, it.level, it.amount) })
 * }
 * ```
 *
 * Copying a stack always gives a [MinecraftItem], also when a plugin would recognise it, since only that keeps everything
 * the one stack holds.
 * Inspecting one gives both.
 */
interface ItemAdapters : EnginePart {
    /** The components it reads and writes. No two adapters can have the same component. */
    val components: List<ComponentAdapter<*>> get() = emptyList()

    /** The items of its own it makes stacks of. */
    val items: List<StackAdapter<*>> get() = emptyList()
}

/**
 * Turns the component at [address] into the tags the game saves it as, and back. Both use the form of the newest release
 * and [refuse] what the other side cannot hold; [Nbt.fields] refuses a field nobody reads.
 */
class ComponentAdapter<C : ItemComponent>(
    val address: ComponentAddress<C>,
    internal val read: ItemTags.(Nbt) -> C,
    internal val write: ItemTags.(C) -> Nbt,
)

/**
 * Makes the stack a plugin gives for an item of the type [item]. It must hold as many as the item says.
 *
 * [recognise] says which item of the plugin a stack is, with the amount of the stack, or null when it is none. Formulas
 * read it beside everything else the stack holds, so it need not keep what a player changed, such as the name. Without
 * it, only the stack itself can be inspected.
 */
class StackAdapter<I : Item>(
    internal val item: Class<I>,
    private val recognise: (ItemStack) -> I? = { null },
    private val make: (I) -> ItemStack,
) {
    internal fun stackOf(item: Item): ItemStack = make(this.item.cast(item))

    /** What the plugin says [stack] is. It gets a copy, so it cannot change the stack it is asked about. */
    internal fun itemOf(stack: ItemStack): I? = recognise(stack.clone())
}

/** The parts of a component that differ between servers: its texts, the items it holds and other components in it. */
interface ItemTags {
    /** The release of the server. */
    val version: GameVersion

    fun text(tag: Nbt): RichText

    fun tag(text: RichText): Nbt

    fun item(tag: Nbt): MinecraftItem

    fun tag(item: Item): Nbt

    /** The components a test compares with, each as the component of an item. */
    fun components(tag: Nbt): Set<ItemComponent>

    fun tag(components: Set<ItemComponent>): Nbt
}
