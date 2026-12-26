package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.key.ComponentType

// What real releases say about themselves, as far as the item tests need it. The newest also has a component
// that Typewriter does not know.

internal val OLD_SERVER = server(GameVersion(1, 21, 4), dataVersion = 4189, more = listOf("hide_tooltip", "hide_additional_tooltip"))
internal val MIDDLE_SERVER = server(GameVersion(1, 21, 5), dataVersion = 4325, more = emptyList())
internal val LATE_SERVER = server(GameVersion(1, 21, 11), dataVersion = 4671, more = emptyList())
internal val NEW_SERVER = server(GameVersion(26, 3), dataVersion = 5023, more = listOf("added_later"))

private fun server(
    version: GameVersion,
    dataVersion: Int,
    more: List<String>,
): ServerItems {
    // Before 1.21.5 the tooltip display is a type of Typewriter only.
    val known = MINECRAFT_COMPONENTS.map { it.address }.filter { version in it.availability }.map { it.type }
    val own = if (version < TAGGED_TEXT_RELEASE) known - ComponentType.of("tooltip_display") else known
    val prototypes =
        mapOf(
            "minecraft:stone" to setOf("max_stack_size", "rarity"),
            "minecraft:bread" to setOf("max_stack_size", "rarity", "food"),
            "minecraft:chest" to setOf("max_stack_size", "rarity", "container"),
        ).mapValues { (_, types) -> types.mapTo(mutableSetOf()) { ComponentType.of(it) } }
    return ServerItems(version, dataVersion, (own + more.map { ComponentType.of(it) }).toSet()) { prototypes[it.key] }
}

/** The tags of [item], with each held item as this translator writes it. */
internal fun ItemTranslator.tags(item: Item): Nbt.Compound = write(item as MinecraftItem) { tags(it) }

/** The tags of [item]'s components alone. */
internal fun ItemTranslator.components(item: Item): Map<String, Nbt> = (tags(item).values.getValue("components") as Nbt.Compound).values

internal fun stack(
    id: String,
    vararg components: Pair<String, Nbt>,
): Nbt.Compound =
    Nbt.Compound(
        mapOf("id" to Nbt.Text("minecraft:$id"), "count" to Nbt.IntValue(1), "components" to record(*components.minecraft())),
    )

internal fun record(vararg fields: Pair<String, Nbt>) = Nbt.Compound(mapOf(*fields))

internal fun list(vararg tags: Nbt) = Nbt.Items(tags.toList())

private fun Array<out Pair<String, Nbt>>.minecraft(): Array<Pair<String, Nbt>> =
    map { (name, tag) -> (if (name.startsWith("!")) "!minecraft:${name.drop(1)}" else "minecraft:$name") to tag }.toTypedArray()
