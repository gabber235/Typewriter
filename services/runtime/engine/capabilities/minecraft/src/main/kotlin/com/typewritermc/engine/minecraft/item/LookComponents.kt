package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemModel
import com.typewritermc.engine.minecraft.key.NamespacedKey
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// How an item looks in a hand, in a slot and in its tooltip.

/** The name a player or an entry gave this one item, as an anvil does. The game shows it in italics. */
@TypewriterType(id = CUSTOM_NAME_TYPE_ID)
@TypewriterDisplay(description = "Gives the item a name in italics, like a name from an anvil.", icon = "mdi:tag-text-outline")
data class CustomName(
    val text: RichText,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<CustomName>("custom_name", CustomName::class.java)
}

/** What the item is called in place of the name of its type. An anvil cannot change it, and a [CustomName] hides it. */
@TypewriterType(id = ITEM_NAME_TYPE_ID)
@TypewriterDisplay(
    description = "Sets the base name. A player can add a custom name at an anvil without losing this one.",
    icon = "mdi:format-title",
)
data class ItemName(
    val text: RichText,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<ItemName>("item_name", ItemName::class.java)
}

/** The lines under the name in the tooltip. */
@TypewriterType(id = LORE_TYPE_ID)
@TypewriterDisplay(description = "Players see these lines below the item name when they hover over it.", icon = "mdi:text-long")
data class Lore(
    val lines: List<RichText>,
) : ItemComponent {
    init {
        require(lines.size <= 256) { "An item can have at most 256 lines of lore, not ${lines.size}." }
    }

    override fun address() = Companion

    companion object : ComponentAddress<Lore>("lore", Lore::class.java)
}

/** The colour of the item's name, by how rare it is. */
@TypewriterType(id = RARITY_TYPE_ID)
@TypewriterDisplay(description = "Changes the colour of the item's name.", icon = "mdi:diamond-stone")
data class Rarity(
    val tier: RarityTier,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<Rarity>("rarity", Rarity::class.java)
}

@TypewriterType(id = RARITY_TIER_TYPE_ID)
enum class RarityTier { Common, Uncommon, Rare, Epic }

/** Whether the item shimmers, whatever its enchantments say. */
@TypewriterType(id = ENCHANTMENT_GLINT_TYPE_ID)
@TypewriterDisplay(description = "Show or hide the shimmer without changing the item's enchantments.", icon = "mdi:shimmer")
data class EnchantmentGlint(
    val shown: Boolean,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<EnchantmentGlint>("enchantment_glint_override", EnchantmentGlint::class.java)
}

/** The model the item is drawn with, in place of the one of its type. */
@TypewriterType(id = SHOWN_MODEL_TYPE_ID)
@TypewriterDisplay(description = "Changes the item's shape and appearance without changing what it does.", icon = "mdi:cube-outline")
data class ShownModel(
    val model: ItemModel,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<ShownModel>("item_model", ShownModel::class.java)
}

/** What a resource pack's model reads to choose how the item looks. */
@TypewriterType(id = CUSTOM_MODEL_DATA_TYPE_ID)
@TypewriterDisplay(description = "A resource pack can use these values to change how the item looks.", icon = "mdi:cube-scan")
data class CustomModelData(
    val floats: List<Float>,
    val flags: List<Boolean>,
    val strings: List<String>,
    val colors: List<Color>,
) : ItemComponent {
    init {
        require(floats.all { it.isFinite() }) { "Model numbers must be finite." }
        colors.forEach { it.requireOpaque() }
    }

    override fun address() = Companion

    companion object : ComponentAddress<CustomModelData>("custom_model_data", CustomModelData::class.java)
}

/** The frame drawn around the tooltip, from a resource pack. */
@TypewriterType(id = TOOLTIP_STYLE_TYPE_ID)
@TypewriterDisplay(description = "Choose a frame from a resource pack for the details players see on hover.", icon = "mdi:card-outline")
data class TooltipStyle(
    val style: NamespacedKey,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<TooltipStyle>("tooltip_style", TooltipStyle::class.java)
}

/**
 * What the tooltip leaves out: all of it, or the lines of the [hidden] components.
 *
 * Before 1.21.5 there was no such component. Hiding the whole tooltip was its own component, another one hid all of
 * [ADDITIONAL] together, and some components had a switch for their own lines. Only what those could say can be kept there.
 */
@TypewriterType(id = TOOLTIP_DISPLAY_TYPE_ID)
@TypewriterDisplay(
    description = "Hide the whole box that appears on hover or just the details you choose.",
    icon = "mdi:tooltip-text-outline",
)
data class TooltipDisplay(
    val hideTooltip: Boolean,
    val hidden: Set<ComponentType>,
) : ItemComponent {
    override fun address() = Companion

    override fun limits(
        version: GameVersion,
        beside: ItemComponents,
    ): List<String> {
        if (version >= TOOLTIP_DISPLAY_RELEASE) return emptyList()
        val own = beside.own().map { it.address().type }
        val alone = if (hidden.containsAll(ADDITIONAL)) hidden - ADDITIONAL else hidden
        return alone.sortedBy { it.key }.mapNotNull { type ->
            when (type) {
                !in WITH_OWN_SWITCH -> {
                    "Minecraft can hide `${type.key}` on its own only from $TOOLTIP_DISPLAY_RELEASE."
                }

                !in own -> {
                    "Before Minecraft $TOOLTIP_DISPLAY_RELEASE `${type.key}` can only be hidden on an item that sets it itself."
                }

                else -> {
                    null
                }
            }
        }
    }

    companion object : ComponentAddress<TooltipDisplay>("tooltip_display", TooltipDisplay::class.java) {
        /** The components whose lines `hide_additional_tooltip` hid before [TOOLTIP_DISPLAY_RELEASE], as the game upgrades it. */
        val ADDITIONAL: Set<ComponentType> =
            setOf(
                "banner_patterns",
                "bees",
                "block_entity_data",
                "block_state",
                "bundle_contents",
                "charged_projectiles",
                "container",
                "container_loot",
                "firework_explosion",
                "fireworks",
                "instrument",
                "map_id",
                "painting/variant",
                "pot_decorations",
                "potion_contents",
                "tropical_fish/pattern",
                "written_book_content",
            ).mapTo(LinkedHashSet()) { ComponentType.of(it) }

        /** The components that had a `show_in_tooltip` switch before [TOOLTIP_DISPLAY_RELEASE]. */
        private val WITH_OWN_SWITCH =
            setOf(
                "attribute_modifiers",
                "can_break",
                "can_place_on",
                "dyed_color",
                "enchantments",
                "jukebox_playable",
                "stored_enchantments",
                "trim",
                "unbreakable",
            ).map { ComponentType.of(it) }
    }
}

/** The colour leather and other dyeable items have. */
@TypewriterType(id = DYED_COLOR_TYPE_ID)
@TypewriterDisplay(description = "Sets the colour of leather armour and other items you can dye.", icon = "mdi:palette-outline")
data class DyedColor(
    val color: Color,
) : ItemComponent {
    init {
        color.requireOpaque()
    }

    override fun address() = Companion

    companion object : ComponentAddress<DyedColor>("dyed_color", DyedColor::class.java)
}

/** The game keeps no transparency for these colours, so one that has it would come back changed. */
internal fun Color.requireOpaque() = require(argb shr 24 == 0xFFu) { "An item colour cannot be transparent." }

const val RARITY_TYPE_ID = "01a2ad93a9627cfd92a6e72d0fdb6805"
const val RARITY_TIER_TYPE_ID = "01a2ad93a9627dff9b33d9b4d1259ee8"
const val ENCHANTMENT_GLINT_TYPE_ID = "01a2ad93a962756bbbd445bb421f514e"
const val SHOWN_MODEL_TYPE_ID = "01a2ad93a96278aaa3d181bc832022a3"
const val CUSTOM_MODEL_DATA_TYPE_ID = "01a2ad93a96272f7aecfc6e09433a91b"
const val TOOLTIP_STYLE_TYPE_ID = "01a2ad93a9627c5f84c09bacf464a2d5"
const val TOOLTIP_DISPLAY_TYPE_ID = "01a2ad93a96278cda6fa4bfa4cad5f45"
const val DYED_COLOR_TYPE_ID = "01a2ad93a962769a9ad3b65870a7d384"
const val CUSTOM_NAME_TYPE_ID = "01a2ad9438597b5db438a1968b5e7a61"
const val ITEM_NAME_TYPE_ID = "01a2ad943859762d9366176b84f9b8b0"
const val LORE_TYPE_ID = "01a2ad94385977b18ce2d05048d31a90"
