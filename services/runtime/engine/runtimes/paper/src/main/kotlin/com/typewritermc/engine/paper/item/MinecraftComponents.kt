package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.BundleContents
import com.typewritermc.engine.minecraft.item.ChargedProjectiles
import com.typewritermc.engine.minecraft.item.ComponentAddress
import com.typewritermc.engine.minecraft.item.Container
import com.typewritermc.engine.minecraft.item.CustomData
import com.typewritermc.engine.minecraft.item.CustomModelData
import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.DamageTaken
import com.typewritermc.engine.minecraft.item.DyedColor
import com.typewritermc.engine.minecraft.item.Enchantable
import com.typewritermc.engine.minecraft.item.EnchantmentGlint
import com.typewritermc.engine.minecraft.item.Enchantments
import com.typewritermc.engine.minecraft.item.Food
import com.typewritermc.engine.minecraft.item.Glider
import com.typewritermc.engine.minecraft.item.IntangibleProjectile
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemName
import com.typewritermc.engine.minecraft.item.JukeboxPlayable
import com.typewritermc.engine.minecraft.item.Lore
import com.typewritermc.engine.minecraft.item.MapId
import com.typewritermc.engine.minecraft.item.MaxDamage
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinimumAttackCharge
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.NoteBlockSound
import com.typewritermc.engine.minecraft.item.OminousBottleAmplifier
import com.typewritermc.engine.minecraft.item.PotDecorations
import com.typewritermc.engine.minecraft.item.PotionDurationScale
import com.typewritermc.engine.minecraft.item.Rarity
import com.typewritermc.engine.minecraft.item.RarityTier
import com.typewritermc.engine.minecraft.item.RepairCost
import com.typewritermc.engine.minecraft.item.ShownModel
import com.typewritermc.engine.minecraft.item.StoredEnchantments
import com.typewritermc.engine.minecraft.item.TooltipDisplay
import com.typewritermc.engine.minecraft.item.TooltipStyle
import com.typewritermc.engine.minecraft.item.Unbreakable
import com.typewritermc.engine.minecraft.item.UseCooldown
import com.typewritermc.engine.minecraft.item.UseRemainder
import com.typewritermc.engine.minecraft.item.Weapon
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.ItemModel
import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.key.NamespacedKey
import com.typewritermc.engine.minecraft.key.SoundEvent
import com.typewritermc.types.Color
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.DurationUnit

// The components of the Minecraft capability as the game saves them, in the form of the newest release.

private val STACK_COMPONENTS: List<ComponentAdapter<*>> =
    listOf(
        whole(MaxStackSize, ::MaxStackSize, MaxStackSize::amount),
        whole(MaxDamage, ::MaxDamage, MaxDamage::amount),
        whole(DamageTaken, ::DamageTaken, DamageTaken::amount),
        whole(RepairCost, ::RepairCost, RepairCost::levels),
        marker(Unbreakable.Address, Unbreakable),
        marker(Glider.Address, Glider),
        marker(IntangibleProjectile.Address, IntangibleProjectile),
        ComponentAdapter(
            Enchantable,
            read = { tag -> tag.fields { Enchantable(required("value", Nbt::wholeNumber)) } },
            write = { compound("value" to Nbt.IntValue(it.value)) },
        ),
        ComponentAdapter(Enchantments, read = { Enchantments(it.levels()) }, write = { it.levels.tag() }),
        ComponentAdapter(StoredEnchantments, read = { StoredEnchantments(it.levels()) }, write = { it.levels.tag() }),
        ComponentAdapter(
            Food,
            read = { tag ->
                tag.fields {
                    Food(
                        nutrition = required("nutrition", Nbt::wholeNumber),
                        saturation = required("saturation", Nbt::decimal),
                        canAlwaysEat = optional("can_always_eat", Nbt::flag) ?: false,
                    )
                }
            },
            write = {
                compound(
                    "nutrition" to Nbt.IntValue(it.nutrition),
                    "saturation" to Nbt.FloatValue(it.saturation),
                    "can_always_eat" to it.canAlwaysEat.tag(),
                )
            },
        ),
        ComponentAdapter(
            UseCooldown,
            read = { tag ->
                tag.fields {
                    UseCooldown(
                        time = required("seconds") { it.duration() },
                        group = optional("cooldown_group") { NamespacedKey.of(it.string()) },
                    )
                }
            },
            write = { compound("seconds" to it.time.tag(), "cooldown_group" to it.group?.let { group -> Nbt.Text(group.key) }) },
        ),
        ComponentAdapter(
            Weapon,
            read = { tag ->
                tag.fields {
                    Weapon(
                        itemDamagePerAttack = optional("item_damage_per_attack", Nbt::wholeNumber) ?: 1,
                        disableBlockingFor = optional("disable_blocking_for_seconds") { it.duration() } ?: Duration.ZERO,
                    )
                }
            },
            write = {
                compound(
                    "item_damage_per_attack" to Nbt.IntValue(it.itemDamagePerAttack),
                    "disable_blocking_for_seconds" to it.disableBlockingFor.tag(),
                )
            },
        ),
        decimal(MinimumAttackCharge, ::MinimumAttackCharge, MinimumAttackCharge::charge),
    )

private val LOOK_COMPONENTS: List<ComponentAdapter<*>> =
    listOf(
        ComponentAdapter(CustomName, read = { CustomName(text(it)) }, write = { tag(it.text) }),
        ComponentAdapter(ItemName, read = { ItemName(text(it)) }, write = { tag(it.text) }),
        ComponentAdapter(Lore, read = { Lore(it.each { line -> text(line) }) }, write = { Nbt.Items(it.lines.map { line -> tag(line) }) }),
        ComponentAdapter(
            Rarity,
            read = { tag ->
                val name = tag.string()
                Rarity(RarityTier.entries.find { it.name.lowercase() == name } ?: refuse("Typewriter has no rarity `$name`."))
            },
            write = { Nbt.Text(it.tier.name.lowercase()) },
        ),
        ComponentAdapter(EnchantmentGlint, read = { EnchantmentGlint(it.flag()) }, write = { it.shown.tag() }),
        named(ShownModel, { ShownModel(ItemModel.of(it)) }, { it.model.key }),
        ComponentAdapter(
            CustomModelData,
            read = { tag ->
                tag.fields {
                    CustomModelData(
                        floats = optional("floats") { it.each(Nbt::decimal) }.orEmpty(),
                        flags = optional("flags") { it.each(Nbt::flag) }.orEmpty(),
                        strings = optional("strings") { it.each(Nbt::string) }.orEmpty(),
                        colors = optional("colors") { it.each(Nbt::color) }.orEmpty(),
                    )
                }
            },
            write = { data ->
                compound(
                    "floats" to Nbt.Items(data.floats.map(Nbt::FloatValue)),
                    "flags" to Nbt.Items(data.flags.map { it.tag() }),
                    "strings" to Nbt.Items(data.strings.map(Nbt::Text)),
                    "colors" to Nbt.Items(data.colors.map { it.tag() }),
                )
            },
        ),
        named(TooltipStyle, { TooltipStyle(NamespacedKey.of(it)) }, { it.style.key }),
        ComponentAdapter(
            TooltipDisplay,
            read = { tag -> tag.fields { readTooltip() } },
            write = { display -> tooltipTag(display.hideTooltip, display.hidden.map { it.key }) },
        ),
        ComponentAdapter(DyedColor, read = { DyedColor(it.color()) }, write = { it.color.tag() }),
    )

private val CONTENT_COMPONENTS: List<ComponentAdapter<*>> =
    listOf(
        ComponentAdapter(
            Container,
            read = { Container(it.slots(this)) },
            write = { container ->
                Nbt.Items(
                    container.slots.toSortedMap().map { (slot, item) ->
                        compound("slot" to Nbt.IntValue(slot), "item" to at(slot.toString()) { tag(item) })
                    },
                )
            },
        ),
        ComponentAdapter(BundleContents, read = { BundleContents(it.each { held -> item(held) }) }, write = { tags(it.items) }),
        ComponentAdapter(
            ChargedProjectiles,
            read = { ChargedProjectiles(it.each { held -> item(held) }) },
            write = { tags(it.projectiles) },
        ),
        ComponentAdapter(
            UseRemainder,
            read = { UseRemainder(at("item") { item(it) }) },
            write = { at("item") { tag(it.item) } },
        ),
        ComponentAdapter(
            CustomData,
            read = { CustomData(it as? Nbt.Compound ?: refuse("Custom data is not a set of fields.")) },
            write = { it.tags },
        ),
        whole(MapId, ::MapId, MapId::number),
        named(JukeboxPlayable, { JukeboxPlayable(JukeboxSong.of(it)) }, { it.song.key }),
        named(NoteBlockSound, { NoteBlockSound(SoundEvent.of(it)) }, { it.sound.key }),
        decimal(PotionDurationScale, ::PotionDurationScale, PotionDurationScale::scale),
        whole(OminousBottleAmplifier, ::OminousBottleAmplifier, OminousBottleAmplifier::amplifier),
        component(PotDecorations, PotDecorationsCodec),
    )

/** An adapter for every component the Minecraft capability has. */
internal val MINECRAFT_COMPONENTS: List<ComponentAdapter<*>> =
    STACK_COMPONENTS + LOOK_COMPONENTS + CONTENT_COMPONENTS + GAME_COMPONENTS

private fun <C : ItemComponent> whole(
    address: ComponentAddress<C>,
    create: (Int) -> C,
    number: (C) -> Int,
) = ComponentAdapter(address, read = { create(it.wholeNumber()) }, write = { Nbt.IntValue(number(it)) })

private fun <C : ItemComponent> decimal(
    address: ComponentAddress<C>,
    create: (Float) -> C,
    number: (C) -> Float,
) = ComponentAdapter(address, read = { create(it.decimal()) }, write = { Nbt.FloatValue(number(it)) })

private fun <C : ItemComponent> named(
    address: ComponentAddress<C>,
    create: (String) -> C,
    key: (C) -> String,
) = ComponentAdapter(address, read = { create(it.string()) }, write = { Nbt.Text(key(it)) })

internal fun <C : ItemComponent> marker(
    address: ComponentAddress<C>,
    component: C,
) = ComponentAdapter(address, read = { tag -> tag.fields { component } }, write = { compound() })

private fun Nbt.levels(): Map<Enchantment, Int> =
    (this as? Nbt.Compound ?: refuse("Enchantments are not a set of levels."))
        .values.entries
        .associate { (key, level) -> at(key) { Enchantment.of(key) to level.wholeNumber() } }

private fun Map<Enchantment, Int>.tag(): Nbt =
    Nbt.Compound(entries.associate { (enchantment, level) -> enchantment.key to Nbt.IntValue(level) })

private fun Nbt.slots(tags: ItemTags): Map<Int, Item> {
    val slots =
        elements().map { entry ->
            entry.fields {
                val slot = required("slot", Nbt::wholeNumber)
                val item = required("item") { it }
                slot to at(slot.toString()) { tags.item(item) }
            }
        }
    if (slots.distinctBy { it.first }.size < slots.size) refuse("Two items are in the same slot.")
    return slots.toMap()
}

private fun ItemTags.tags(items: List<Item>): Nbt = Nbt.Items(items.mapIndexed { place, item -> at(place.toString()) { tag(item) } })

internal fun NbtFields.readTooltip(): TooltipDisplay =
    TooltipDisplay(
        hideTooltip = optional("hide_tooltip", Nbt::flag) ?: false,
        hidden =
            optional("hidden_components") { types -> types.each { ComponentType.of(it.string()) } }
                .orEmpty()
                .toSet(),
    )

internal fun tooltipTag(
    hideTooltip: Boolean,
    hidden: Collection<String>,
): Nbt = compound("hide_tooltip" to hideTooltip.tag(), "hidden_components" to Nbt.Items(hidden.sorted().map(Nbt::Text)))

/** The game keeps a colour as red, green and blue in one number. */
internal fun Nbt.color(): Color {
    val rgb = wholeNumber()
    if (rgb ushr RGB_BITS != 0) refuse("This colour holds more than red, green and blue.")
    return Color(OPAQUE or rgb.toUInt())
}

internal fun Color.tag(): Nbt = Nbt.IntValue((argb and OPAQUE.inv()).toInt())

/**
 * The time a number of seconds stands for. The game keeps seconds in 32 bits, where a tenth is not exactly a tenth, so this
 * reads the short number a creator wrote and checks that it is saved as the same bits.
 */
internal fun Nbt.duration(): Duration {
    val seconds = decimal()
    val time = seconds.toString().toDouble().seconds
    if (time.toDouble(DurationUnit.SECONDS).toFloat() != seconds || time.inWholeMilliseconds.milliseconds != time) {
        refuse("A time of $seconds seconds is finer than Typewriter keeps.")
    }
    return time
}

internal fun Duration.tag(): Nbt {
    val tag = Nbt.FloatValue(toDouble(DurationUnit.SECONDS).toFloat())
    if (tag.duration() != this) refuse("The game cannot keep a time of $this exactly.")
    return tag
}

private const val RGB_BITS = 24
private const val OPAQUE = 0xFF000000u
