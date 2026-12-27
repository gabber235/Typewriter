package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.TooltipDisplay

// Until 1.21.5 each component said itself whether its lines show, next to its value. Adapters only know the later form, so
// these two move everything between them, the way the game upgrades its own items.

/** These components of a stack from before 1.21.5 in the later form. */
internal fun Map<String, Nbt>.fromOldTooltip(): Map<String, Nbt> {
    val hidden = mutableSetOf<String>()
    val later = LinkedHashMap<String, Nbt>()
    for ((key, tag) in this) {
        when (key) {
            HIDE_TOOLTIP -> {
                Unit
            }

            HIDE_ADDITIONAL -> {
                hidden += TooltipDisplay.ADDITIONAL.map { it.key }
            }

            in VALUE_FIELD -> {
                val fields = (tag as? Nbt.Compound ?: refuse("`$key` is not a set of fields.")).values
                if (fields[SWITCH]?.flag() == false) hidden += key
                val value = fields - SWITCH
                // With any other field beside it the value stays as it is, and its adapter refuses it.
                later[key] = value[VALUE_FIELD.getValue(key)]?.takeIf { value.size == 1 } ?: Nbt.Compound(value)
            }

            else -> {
                later[key] = tag
            }
        }
    }
    val all = HIDE_TOOLTIP in this
    if (all || hidden.isNotEmpty()) later[TOOLTIP_DISPLAY] = tooltipTag(all, hidden)
    return later
}

/** These components in the form a server before 1.21.5 reads, or a refusal when it cannot hide the same lines. */
internal fun Map<String, Nbt>.toOldTooltip(): Map<String, Nbt> {
    val display = this[TOOLTIP_DISPLAY]?.fields { readTooltip() } ?: TooltipDisplay(hideTooltip = false, hidden = emptySet())
    val additional = display.hidden.containsAll(TooltipDisplay.ADDITIONAL)
    val alone = (if (additional) display.hidden - TooltipDisplay.ADDITIONAL else display.hidden).map { it.key }
    // An older server never hides a tooltip by default, so there is nothing to remove there.
    val components = this - TOOLTIP_DISPLAY - "!$TOOLTIP_DISPLAY"
    requireSwitches(alone, components)
    val older = components.mapValuesTo(LinkedHashMap<String, Nbt>()) { (key, tag) -> tag.withOldSwitch(key, hidden = key in alone) }
    if (display.hideTooltip) older[HIDE_TOOLTIP] = compound()
    if (additional) older[HIDE_ADDITIONAL] = compound()
    return older
}

private fun requireSwitches(
    hidden: List<String>,
    components: Map<String, Nbt>,
) {
    val without = hidden.filter { it !in VALUE_FIELD || it !in components }
    if (without.isNotEmpty()) {
        refuse("Before Minecraft $TAGGED_TEXT_RELEASE these cannot be hidden alone: ${without.sorted().joinToString()}.")
    }
}

/** The value of the component [key] beside its switch, or as it is when the component never had one. */
private fun Nbt.withOldSwitch(
    key: String,
    hidden: Boolean,
): Nbt {
    if (key !in VALUE_FIELD) return this
    val fields = VALUE_FIELD.getValue(key)?.let { mapOf(it to this) } ?: (this as Nbt.Compound).values
    return Nbt.Compound(if (hidden) fields + (SWITCH to false.tag()) else fields)
}

private const val TOOLTIP_DISPLAY = "minecraft:tooltip_display"
private const val HIDE_TOOLTIP = "minecraft:hide_tooltip"
private const val HIDE_ADDITIONAL = "minecraft:hide_additional_tooltip"
private const val SWITCH = "show_in_tooltip"

/** The components that had the switch, with the field their value was in when they had no other fields. */
private val VALUE_FIELD: Map<String, String?> =
    mapOf(
        "minecraft:attribute_modifiers" to "modifiers",
        "minecraft:can_break" to "predicates",
        "minecraft:can_place_on" to "predicates",
        "minecraft:dyed_color" to "rgb",
        "minecraft:enchantments" to "levels",
        "minecraft:jukebox_playable" to "song",
        "minecraft:stored_enchantments" to "levels",
        "minecraft:trim" to null,
        "minecraft:unbreakable" to null,
    )
