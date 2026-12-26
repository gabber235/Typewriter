package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.JukeboxPlayable
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.TooltipDisplay
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.text.RichText

/** What one server says about its game. */
internal class ServerItems(
    val version: GameVersion,
    val dataVersion: Int,
    /** Every component the server has. */
    val components: Set<ComponentType>,
    val defaultSong: (ItemType) -> JukeboxPlayable? = { null },
    /** The components an item of this type has by itself, or null when the server has no such item. */
    val prototype: (ItemType) -> Set<ComponentType>?,
)

/**
 * Turns an item into the tags [server] saves it as, and back. It either keeps everything or throws [Unfaithful] with
 * every part it cannot keep, so no caller can end up with part of an item.
 */
internal class ItemTranslator(
    private val server: ServerItems,
    adapters: List<ComponentAdapter<*>> = MINECRAFT_COMPONENTS,
) {
    private val texts = TextTags(server.version, server.dataVersion)
    private val oldTooltip = server.version < TAGGED_TEXT_RELEASE
    private val adapters: Map<ComponentType, ComponentAdapter<*>> =
        adapters.groupBy { it.address.type }.mapValues { (type, same) ->
            require(same.size == 1) { "The component `${type.key}` has ${same.size} adapters, but it can have only one." }
            same.single()
        }

    /** The item a saved [stack] is, with the changes to its type exactly as the server keeps them. */
    fun read(stack: Nbt): MinecraftItem {
        // From 26.1 on a held item without changes can be only its key.
        if (stack is Nbt.Text) return allowed { MinecraftItem(ItemType.of(stack.value)) }
        return stack.fields {
            val type = required("id") { ItemType.of(it.string()) }
            val amount = optional("count", Nbt::wholeNumber) ?: 1
            // Read outside its field, since the path to a problem names the component right after the item.
            val saved = optional("components") { it as? Nbt.Compound ?: refuse("This is not a set of components.") }
            val components = readComponents(saved?.values.orEmpty())
            allowed { MinecraftItem(type, amount, components) }
        }
    }

    private fun readComponents(saved: Map<String, Nbt>): ItemComponents.Inherited {
        val overrides = linkedSetOf<ItemComponent>()
        val removed = linkedSetOf<ComponentType>()
        val problems = Problems()
        for ((key, tag) in if (oldTooltip) saved.fromOldTooltip() else saved) {
            if (key.startsWith(REMOVED)) {
                removed += ComponentType.of(key.removePrefix(REMOVED))
            } else {
                problems.attempt(key) { adapter(ComponentType.of(key)).run { reading.read(tag) } }?.let(overrides::add)
            }
        }
        problems.requireNone()
        return ItemComponents.Inherited(overrides, removed)
    }

    /** The tags of [item] for this server. [held] makes the tags of an item inside it. */
    fun write(
        item: MinecraftItem,
        held: (Item) -> Nbt,
    ): Nbt.Compound {
        item.mismatches(server.version).let { if (it.isNotEmpty()) throw Unfaithful(it) }
        val prototype = prototype(item.type)
        val changes = item.components.over(prototype)
        val problems = Problems()
        val written = writeOwn(changes, Tags(held), problems)
        if (oldTooltip && item.components is ItemComponents.Exact && keepsSong(item)) written.remove(JukeboxPlayable.type.key)
        for (type in changes.removed) {
            problems.attempt(type.key) { if (isRemovable(type)) written[REMOVED + type.key] = compound() }
        }
        return compound(
            "id" to Nbt.Text(item.type.key),
            "count" to Nbt.IntValue(item.amount),
            "components" to asSaved(written, problems),
        )
    }

    // On 1.21.4 setting the same song replaces the disc's native key with a registry holder.
    // The game treats that as a different stack. Only an exact copy may omit a redundant override.
    private fun keepsSong(item: MinecraftItem): Boolean {
        val song = item.components[JukeboxPlayable] ?: return false
        return JukeboxPlayable.type !in item.components[TooltipDisplay]?.hidden.orEmpty() && song == server.defaultSong(item.type)
    }

    private fun writeOwn(
        components: ItemComponents,
        tags: ItemTags,
        problems: Problems,
    ): MutableMap<String, Nbt> {
        val written = LinkedHashMap<String, Nbt>()
        for (type in components.own().map { it.address().type }) {
            problems.attempt(type.key) { adapter(type).tagIn(components, tags) }?.let { written[type.key] = it }
        }
        return written
    }

    /** The [written] components in the form this server reads, once it certainly has each of them. */
    private fun asSaved(
        written: Map<String, Nbt>,
        problems: Problems,
    ): Nbt.Compound {
        problems.requireNone()
        val saved = if (oldTooltip) written.toOldTooltip() else written
        for (key in saved.keys) {
            problems.attempt(key.removePrefix(REMOVED)) {
                if (ComponentType.of(key.removePrefix(REMOVED)) !in server.components) refuse("This server has no such component.")
            }
        }
        problems.requireNone()
        return Nbt.Compound(saved)
    }

    /** Whether the server has to be told to remove [type]. One it is too old for is not there to begin with. */
    private fun isRemovable(type: ComponentType): Boolean {
        val since = adapters[type]?.address?.availability?.since
        return since == null || server.version >= since
    }

    /**
     * Refuses when the server kept something else than it was [sent]. It leaves out a change that is already the default of
     * the item, which means the same.
     */
    fun requireKept(
        sent: Nbt.Compound,
        kept: Nbt.Compound,
        held: (Item) -> Nbt,
    ) {
        val type = ItemType.of(sent.values.getValue("id").string())
        if (sent.values["id"] != kept.values["id"]) refuse("The server made another item of `${type.key}`.")
        if (sent.values["count"] != (kept.values["count"] ?: Nbt.IntValue(1))) refuse("The server made another amount.")
        val prototype = prototype(type)
        val asked = sent.components()
        val found = kept.components()
        // Only needed when the server words something differently, which says the same once it is read and written again.
        val reworded by lazy(LazyThreadSafetyMode.NONE) { write(read(kept), held).components() }
        val problems = Problems()
        for ((key, tag) in asked) {
            val component = key.removePrefix(REMOVED)
            val isRemoved = component != key
            problems.attempt(component) {
                val same = found[key]
                if (same == null) {
                    if ((ComponentType.of(component) in prototype) == isRemoved) refuse("The server did not keep this.")
                } else if (!isRemoved && !same.saysTheSameAs(tag, component) && reworded[key] != tag) {
                    refuse("The server changed this.")
                }
            }
        }
        for (key in found.keys - asked.keys) problems.attempt<Unit>(key.removePrefix(REMOVED)) { refuse("The server added this.") }
        problems.requireNone()
    }

    private fun prototype(type: ItemType): Set<ComponentType> = server.prototype(type) ?: refuse("This server has no item `${type.key}`.")

    private fun adapter(type: ComponentType): ComponentAdapter<*> = adapters[type] ?: refuse("Typewriter cannot keep this component yet.")

    private fun <C : ItemComponent> ComponentAdapter<C>.tagIn(
        components: ItemComponents,
        tags: ItemTags,
    ): Nbt = tags.write(components[address] ?: refuse("Another type stands for this component than the one Paper can make."))

    private val reading = Tags { error("Reading an item writes none.") }

    private inner class Tags(
        private val held: (Item) -> Nbt,
    ) : ItemTags {
        override val version: GameVersion = server.version

        override fun text(tag: Nbt): RichText = texts.read(tag)

        override fun tag(text: RichText): Nbt = texts.write(text)

        override fun item(tag: Nbt): MinecraftItem = read(tag)

        override fun tag(item: Item): Nbt = held(item)

        override fun components(tag: Nbt): Set<ItemComponent> {
            val saved = (tag as? Nbt.Compound ?: refuse("This is not a set of components.")).values
            val read = readComponents(saved)
            if (read.removed.isNotEmpty()) refuse("A test cannot take a component away.")
            return read.overrides
        }

        override fun tag(components: Set<ItemComponent>): Nbt {
            val problems = Problems()
            return asSaved(writeOwn(ItemComponents.Exact(components), this, problems), problems)
        }
    }
}

/** Whether both tags of [component] are equal, also when one leaves out that an item it holds is a single one. */
private fun Nbt.saysTheSameAs(
    other: Nbt,
    component: String,
): Boolean = this == other || (component != CUSTOM_DATA && withoutSingleCounts() == other.withoutSingleCounts())

/** This tag without a count of one on the items it holds, which the game leaves out from 26.1 on. Plugin data stays as it is. */
private fun Nbt.withoutSingleCounts(): Nbt =
    when (this) {
        is Nbt.Items -> {
            Nbt.Items(values.map { it.withoutSingleCounts() })
        }

        is Nbt.Compound -> {
            val isItem = "id" in values && STACK_FIELDS.containsAll(values.keys)
            val said = if (isItem && values["count"] == Nbt.IntValue(1)) values - "count" else values
            Nbt.Compound(said.mapValues { (name, tag) -> if (name == CUSTOM_DATA) tag else tag.withoutSingleCounts() })
        }

        else -> {
            this
        }
    }

private val STACK_FIELDS = setOf("id", "count", "components")
private const val CUSTOM_DATA = "minecraft:custom_data"

private fun Nbt.Compound.components(): Map<String, Nbt> = (values["components"] as Nbt.Compound?)?.values.orEmpty()

/** Stands before the key of a component that an item's type has and this item does not. */
private const val REMOVED = "!"
