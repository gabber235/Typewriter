@file:Suppress("UnstableApiUsage", "DEPRECATION")

package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.heldDefaults
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import io.papermc.paper.datacomponent.DataComponentType
import org.bukkit.NamespacedKey
import org.bukkit.Registry
import org.bukkit.Server
import org.bukkit.inventory.ItemStack

/** What copying a stack gave: an item that holds all of it, or every reason it cannot. */
sealed interface CopiedItem {
    data class Exact(
        val item: MinecraftItem,
    ) : CopiedItem

    data class Refused(
        val problems: List<ItemMismatch>,
    ) : CopiedItem
}

/** What inspecting a stack gave: all it is, or every reason Typewriter cannot tell. */
sealed interface InspectedStack {
    data class Exact(
        val item: FoundItem,
    ) : InspectedStack

    data class Refused(
        val problems: List<ItemMismatch>,
    ) : InspectedStack
}

/** What making a stack gave: one that is all the item says, or every reason this server cannot make it. */
sealed interface MadeStack {
    data class Exact(
        val stack: ItemStack,
    ) : MadeStack

    data class Refused(
        val problems: List<ItemMismatch>,
    ) : MadeStack
}

/**
 * Makes the stacks of items on this Paper, and copies stacks into items. Neither changes anything on the server, and each
 * says exactly what it cannot keep instead of leaving it out, so ask before taking or giving anything.
 *
 * Paper's typed components miss some, `custom_data` among them, so both go through the form the server saves stacks in.
 */
class PaperItems(
    private val server: Server,
    extensions: List<ItemAdapters>,
) {
    private val makers = extensions.flatMap { it.items }
    private val adapters = MINECRAFT_COMPONENTS + extensions.flatMap { it.components }

    // The registries of Paper are only complete once the server runs.
    private val version by lazy { GameVersion.parse(server.minecraftVersion) }
    private val saved by lazy { SavedNbt(version) }
    private val translator: ItemTranslator by lazy { ItemTranslator(serverItems(), adapters) }
    private val defaults = TypeDefaults(read = { translator.read(tags(it)) }, make = ::make)

    /** A stack of [item]. */
    fun stack(item: Item): MadeStack =
        try {
            MadeStack.Exact(make(item))
        } catch (refusal: Unfaithful) {
            MadeStack.Refused(refusal.problems)
        }

    /** The item [stack] is, with only what it changes of its type, so a server gives its own defaults for the rest. */
    fun copy(stack: ItemStack): CopiedItem =
        try {
            if (stack.isEmpty) refuse("There is no item here.")
            CopiedItem.Exact(translator.read(tags(stack)))
        } catch (refusal: Unfaithful) {
            CopiedItem.Refused(refusal.problems)
        }

    /** As [copy], with everything this server gives the type of the item written out, so it is the same on every server. */
    fun copyWithDefaults(stack: ItemStack): CopiedItem =
        when (val copied = copy(stack)) {
            is CopiedItem.Refused -> {
                copied
            }

            is CopiedItem.Exact -> {
                try {
                    CopiedItem.Exact(copied.item.writtenOut(defaults::of))
                } catch (refusal: Unfaithful) {
                    CopiedItem.Refused(refusal.problems)
                }
            }
        }

    /** What [stack] is, as the game and as the plugin that made it describe it, for a formula to recognise it by. */
    fun inspect(stack: ItemStack): InspectedStack =
        try {
            if (stack.isEmpty) refuse("There is no item here.")
            val forms = attempt("A plugin failed to look at this item") { makers.mapNotNull { it.itemOf(stack) } }
            val item = translator.read(tags(stack))
            val held = item.heldDefaults(defaults::of)
            InspectedStack.Exact(FoundItem(item, forms.only(stack.amount), defaults.of(item.type), held))
        } catch (refusal: Unfaithful) {
            InspectedStack.Refused(refusal.problems)
        }

    /** What this server gives a new item of [type] by itself. */
    internal fun defaultsOf(type: ItemType): ItemDefaults = defaults.of(type)

    internal fun forgetDefaults() = defaults.forget()

    private fun make(item: Item): ItemStack {
        if (item !is MinecraftItem) return makeWithPlugin(item)
        val sent = translator.write(item, ::held)
        // Unlike reading saved bytes, which drops a broken component on 1.21.4 and 1.21.5, this fails on every release.
        val stack = attempt("The server refused this item") { server.itemFactory.createItemStack(sent.toCommand()) }
        stack.amount = item.amount
        translator.requireKept(sent, tags(stack), ::held)
        return stack
    }

    private fun makeWithPlugin(item: Item): ItemStack {
        val maker = makers.singleOrNull { it.item == item.javaClass } ?: refuse("No plugin here makes a ${item.javaClass.simpleName}.")
        val stack = allowed { maker.stackOf(item) }
        if (stack.isEmpty) refuse("The plugin made no item.")
        if (stack.amount != item.amount) refuse("The plugin made ${stack.amount} items instead of ${item.amount}.")
        return stack
    }

    /** The tags of an item inside another, as this server saves that item on its own. */
    private fun held(item: Item): Nbt = tags(make(item))

    /** Everything [stack] holds. Refuses a stack that saving would change, such as one with a component the game never saves. */
    private fun tags(stack: ItemStack): Nbt.Compound {
        val bytes = attempt("The server cannot save this item", stack::serializeAsBytes)
        val tags = Nbt.Compound(saved.read(bytes).values - "DataVersion")
        val loaded = attempt("The server cannot load this item once it is saved") { ItemStack.deserializeBytes(bytes) }
        if (loaded != stack) refuse("The server does not save all of this item.${unsaved(stack, tags)}")
        return tags
    }

    private fun unsaved(
        stack: ItemStack,
        tags: Nbt.Compound,
    ): String {
        val kept = (tags.values["components"] as? Nbt.Compound)?.values.orEmpty()
        val lost =
            stack.dataTypes
                .filter(stack::isDataOverridden)
                .map { it.key().asString() }
                .filter { it !in kept }
        return if (lost.isEmpty()) "" else " It loses ${lost.sorted().joinToString { "`$it`" }}."
    }

    private fun serverItems() =
        ServerItems(
            version = version,
            dataVersion = server.unsafe.dataVersion,
            components = Registry.DATA_COMPONENT_TYPE.mapTo(HashSet()) { it.type },
            defaultSong = defaults::song,
            prototype = { type ->
                NamespacedKey
                    .fromString(type.key)
                    ?.let { Registry.ITEM.get(it) }
                    ?.defaultDataTypes
                    ?.mapTo(HashSet()) { it.type }
            },
        )
}

/** The one form plugins recognised in a stack of [amount], or null when none did. */
internal fun List<Item>.only(amount: Int): Item? {
    if (size > 1) refuse("More than one plugin says this item is theirs: ${joinToString { it.javaClass.simpleName }}.")
    val form = singleOrNull() ?: return null
    if (form.amount != amount) refuse("The plugin says these are ${form.amount} items instead of $amount.")
    return form
}

internal val DataComponentType.type: ComponentType get() = ComponentType(key().asString())

/** Paper reports what it cannot make or save with exceptions of many types. Each becomes a refusal that keeps its cause. */
internal fun <T> attempt(
    failure: String,
    make: () -> T,
): T = runCatching(make).getOrElse { cause -> refuse("$failure: ${(cause.cause ?: cause).message}", cause) }

/** This stack as `/give` names it, without its count. */
internal fun Nbt.Compound.toCommand(): String {
    val components = (values.getValue("components") as Nbt.Compound).values
    return components.entries.joinToString(",", values.getValue("id").string() + "[", "]") { (key, tag) ->
        if (key.startsWith('!')) key else "$key=${tag.toSnbt()}"
    }
}
