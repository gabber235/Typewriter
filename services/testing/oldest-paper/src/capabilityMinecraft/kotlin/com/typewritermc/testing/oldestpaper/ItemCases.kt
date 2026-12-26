package com.typewritermc.testing.oldestpaper

import com.typewritermc.engine.minecraft.item.AttributeModifier
import com.typewritermc.engine.minecraft.item.AttributeModifiers
import com.typewritermc.engine.minecraft.item.AttributeOperation
import com.typewritermc.engine.minecraft.item.BundleContents
import com.typewritermc.engine.minecraft.item.Container
import com.typewritermc.engine.minecraft.item.CustomData
import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.DamageTaken
import com.typewritermc.engine.minecraft.item.Enchantments
import com.typewritermc.engine.minecraft.item.EquipmentSlotGroup
import com.typewritermc.engine.minecraft.item.Food
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.Lore
import com.typewritermc.engine.minecraft.item.MaxDamage
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.PotionContents
import com.typewritermc.engine.minecraft.item.StatusEffect
import com.typewritermc.engine.minecraft.item.TooltipDisplay
import com.typewritermc.engine.minecraft.item.Unbreakable
import com.typewritermc.engine.minecraft.item.Weapon
import com.typewritermc.engine.minecraft.key.Attribute
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.NamespacedKey
import com.typewritermc.engine.minecraft.key.Potion
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.types.Color
import kotlin.time.Duration.Companion.seconds

private fun item(
    type: String,
    vararg components: ItemComponent,
    removed: Set<ComponentType> = emptySet(),
) = MinecraftItem(ItemType.of(type), components = ItemComponents.Inherited(components.toSet(), removed))

/** What a creator hands out: this release writes its texts and hidden lines differently from every later one. */
private val ticket =
    item(
        "paper",
        CustomName(RichText("<red>Ferry ticket")),
        Lore(listOf(RichText("<gray>One crossing"), RichText(""), RichText("<bold>Keep it"))),
        Enchantments(mapOf(Enchantment.of("sharpness") to 255)),
        Unbreakable,
        TooltipDisplay(hideTooltip = true, hidden = TooltipDisplay.ADDITIONAL + Enchantments.type + Unbreakable.Address.type),
        CustomData(Nbt.Compound(mapOf("ferry" to Nbt.Compound(mapOf("line" to Nbt.IntValue(7), "name" to Nbt.Text("it's \"late\"\n")))))),
    ).withAmount(3)

private val stale = item("bread", MaxStackSize(1), removed = setOf(Food.type))

/** Items the oldest server must make and give back unchanged, by what each one shows. */
val KEPT_ITEMS: Map<String, MinecraftItem> =
    mapOf(
        "a named ticket with plugin data and hidden lines" to ticket,
        "bread that cannot be eaten" to stale,
        "a worn sword with its own attributes" to
            item(
                "diamond_sword",
                MaxDamage(250),
                DamageTaken(12),
                AttributeModifiers(
                    listOf(
                        AttributeModifier(
                            attribute = Attribute.of("attack_damage"),
                            id = NamespacedKey("ferry:oar"),
                            amount = 0.1,
                            operation = AttributeOperation.AddMultipliedBase,
                            slot = EquipmentSlotGroup.MainHand,
                        ),
                    ),
                ),
            ),
        "a potion with a colour and an endless effect" to
            item(
                "potion",
                PotionContents(
                    potion = Potion.of("swiftness"),
                    color = Color.parseRgb("#CC3311"),
                    effects = listOf(StatusEffect(PotionEffectType.of("speed"), amplifier = 2, duration = null), poison()),
                    name = "ferry",
                ),
            ),
        "a shulker box that holds changed items" to item("shulker_box", Container(mapOf(0 to ticket, 26 to stale))),
        "a bundle that holds a changed item" to item("bundle", BundleContents(listOf(ticket))),
    )

private fun poison() = StatusEffect(PotionEffectType.of("poison"), duration = 30.seconds, ambient = true, showParticles = false)

/** An [item] the oldest server cannot make, and what the refusal must [name] so a creator knows why. */
class RefusedItem(
    val item: MinecraftItem,
    val name: String,
)

/** Items the oldest server must refuse instead of making without the part it lacks. */
val REFUSED_ITEMS: Map<String, RefusedItem> =
    mapOf(
        "a component of a later release" to RefusedItem(item("stick", Weapon(2, 5.seconds)), name = "1.21.5"),
        "an enchantment the server does not have" to
            RefusedItem(item("stick", Enchantments(mapOf(Enchantment.of("mypack:swift") to 1))), name = "mypack:swift"),
    )
