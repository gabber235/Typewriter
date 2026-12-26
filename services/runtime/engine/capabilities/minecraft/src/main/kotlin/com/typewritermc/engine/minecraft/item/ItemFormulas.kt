package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.formula.TypewriterFormulaProvider

/**
 * Changing and recognising items. Reading a component gives what the item says itself: null can also mean that the
 * item has a default its server knows. To recognise an item, ask for what makes it that item, such as a tag in its
 * [customData], and leave out what a creator may change, such as its name.
 */
@TypewriterFormulaProvider
object ItemFormulas {
    /** This item with [component], in place of any other of its kind. */
    fun MinecraftItem.with(component: ItemComponent): MinecraftItem = copy(components = components.setting(component))

    /** This item without the component [type], also when its type has it by default. */
    fun MinecraftItem.without(type: ComponentType): MinecraftItem = copy(components = components.removing(type))

    /** Whether [other] is the same item in every detail but its amount. */
    fun Item.isLike(other: Item): Boolean = withAmount(other.amount) == other

    /** What plugins and datapacks keep on the item. */
    val MinecraftItem.customData: Nbt.Compound? get() = components[CustomData]?.tags

    /** The tag [name] in here, or null without one. */
    fun Nbt.Compound.tag(name: String): Nbt? = values[name]

    /** The text under [name], or null when there is none or it is no text. */
    fun Nbt.Compound.text(name: String): String? = (values[name] as? Nbt.Text)?.value

    /** The whole number under [name] in any width, or null when there is none or it is no whole number. */
    fun Nbt.Compound.wholeNumber(name: String): Long? =
        when (val tag = values[name]) {
            is Nbt.ByteValue -> tag.value.toLong()
            is Nbt.ShortValue -> tag.value.toLong()
            is Nbt.IntValue -> tag.value.toLong()
            is Nbt.LongValue -> tag.value
            else -> null
        }

    /** The tags grouped under [name], such as `PublicBukkitValues`, or null when there are none. */
    fun Nbt.Compound.compound(name: String): Nbt.Compound? = values[name] as? Nbt.Compound

    /** The name this one item was given, which is not proof of what it is: anyone can rename an item. */
    val MinecraftItem.customName: RichText? get() = components[CustomName]?.text

    /** The enchantments at work on the item. */
    val MinecraftItem.enchantments: Enchantments? get() = components[Enchantments]

    /** How much damage the item says it has taken. */
    val MinecraftItem.damageTaken: Int? get() = components[DamageTaken]?.amount
}
