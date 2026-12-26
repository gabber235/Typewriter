@file:Suppress("UnstableApiUsage")

package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.AttackAnimation
import com.typewritermc.engine.minecraft.item.AttributeModifiers
import com.typewritermc.engine.minecraft.item.BreakSound
import com.typewritermc.engine.minecraft.item.Enchantments
import com.typewritermc.engine.minecraft.item.InteractAnimation
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.ItemSound
import com.typewritermc.engine.minecraft.item.JukeboxPlayable
import com.typewritermc.engine.minecraft.item.Lore
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Rarity
import com.typewritermc.engine.minecraft.item.RarityTier
import com.typewritermc.engine.minecraft.item.RepairCost
import com.typewritermc.engine.minecraft.item.SwingAnimation
import com.typewritermc.engine.minecraft.item.TooltipDisplay
import com.typewritermc.engine.minecraft.item.UseEffects
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.key.SoundEvent
import io.papermc.paper.datacomponent.DataComponentType
import io.papermc.paper.datacomponent.DataComponentTypes
import org.bukkit.NamespacedKey
import org.bukkit.Registry
import org.bukkit.inventory.ItemStack
import java.util.concurrent.ConcurrentHashMap
import org.bukkit.inventory.ItemType as PaperItemType

/**
 * What this server gives each item type by itself. A server saves only what a stack changes of its type, so a default
 * is copied onto a stack of another type, where it is a change, and [read] from there. What every type has in common
 * changes nothing there either: for those, the server is asked whether [make] with the usual value changes the item.
 */
internal class TypeDefaults(
    private val read: (ItemStack) -> MinecraftItem,
    private val make: (MinecraftItem) -> ItemStack,
) {
    // Only a reload can change them, and finding them takes many saves.
    private val known = ConcurrentHashMap<ItemType, ItemDefaults>()

    fun of(type: ItemType): ItemDefaults = known.computeIfAbsent(type, ::find)

    /** Finds them anew from here on, after the server loaded its data packs again. */
    fun forget() = known.clear()

    private fun find(type: ItemType): ItemDefaults {
        val own = type.key.paperType() ?: return ItemDefaults()
        val values = own.defaultDataTypes.associate { it.type to (copied(own, it) ?: usual(type, own, it.type)) }
        return ItemDefaults(values.values.filterNotNull().toSet(), values.filterValues { it == null }.keys)
    }

    fun song(type: ItemType): JukeboxPlayable? = of(type).components.filterIsInstance<JukeboxPlayable>().singleOrNull()

    private fun copied(
        own: PaperItemType,
        component: DataComponentType,
    ): ItemComponent? {
        // A disc on 1.21.4 holds its song by key. Saving it on a carrier and loading it back resolves
        // the key to a holder, which the game considers a change. Ask Paper for the key directly.
        if (component.type == JukeboxPlayable.type) {
            return unlessRefused {
                val song = own.getDefaultData(DataComponentTypes.JUKEBOX_PLAYABLE)?.jukeboxSong()
                song?.let { JukeboxPlayable(JukeboxSong.of(it.key.asString())) }
            }
        }
        return CARRIERS.firstNotNullOfOrNull { key ->
            unlessRefused {
                val carrier = key.paperType()?.createItemStack() ?: refuse("This server has no `$key`.")
                // The game refuses a stack that can both break and hold more than one item, so its size comes along.
                carrier.copyDataFrom(own.createItemStack()) { it == component || it.type == MaxStackSize.type }
                read(carrier).components.own().find { it.address().type == component.type }
            }
        }
    }

    private fun usual(
        type: ItemType,
        own: PaperItemType,
        component: ComponentType,
    ): ItemComponent? =
        USUAL_DEFAULTS.find { it.address().type == component }?.takeIf { value ->
            val restated = unlessRefused { make(MinecraftItem(type, components = ItemComponents.Inherited(setOf(value)))) }
            restated == own.createItemStack()
        }

    /** What [find] gives, or null when this server or Typewriter cannot do it. */
    private fun <T : Any> unlessRefused(find: () -> T?): T? {
        try {
            return attempt("The server cannot tell a default", find)
        } catch (_: Unfaithful) {
            return null
        }
    }

    private companion object {
        /** Two types, so that each has another one to be copied onto. */
        val CARRIERS = listOf("minecraft:stone", "minecraft:dirt")
    }
}

/**
 * What the game gives nearly every item, the carriers among them. A default missing here is unread on those items, so it
 * needs every one the carriers share. A wrong value does no harm, since the server is asked about each.
 */
internal val USUAL_DEFAULTS: List<ItemComponent> =
    listOf(
        MaxStackSize(64),
        Rarity(RarityTier.Common),
        RepairCost(0),
        Lore(emptyList()),
        Enchantments(emptyMap()),
        TooltipDisplay(hideTooltip = false, hidden = emptySet()),
        AttributeModifiers(emptyList()),
        BreakSound(ItemSound.Named(SoundEvent.of("entity.item.break"))),
        UseEffects(),
        SwingAnimation(),
        AttackAnimation(),
        InteractAnimation(),
    )

private fun String.paperType(): PaperItemType? = NamespacedKey.fromString(this)?.let { Registry.ITEM.get(it) }
