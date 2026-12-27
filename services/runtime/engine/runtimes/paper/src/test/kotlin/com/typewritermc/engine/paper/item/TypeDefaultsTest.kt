package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.Nbt
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

private val onEveryRelease: List<Pair<String, Nbt>> =
    listOf(
        "lore" to list(),
        "max_stack_size" to Nbt.IntValue(64),
        "rarity" to Nbt.Text("common"),
        "repair_cost" to Nbt.IntValue(0),
    )

private val sinceTooltipDisplay: List<Pair<String, Nbt>> =
    onEveryRelease +
        listOf(
            "attribute_modifiers" to list(),
            "break_sound" to Nbt.Text("minecraft:entity.item.break"),
            "enchantments" to record(),
            "tooltip_display" to record(),
        )

/**
 * The defaults that stone, dirt and paper all have, as the item report of each release words them. None of them is a
 * change on a carrier, so one without a usual value is a default nobody can read, on nearly every item.
 */
private val sharedDefaults: Map<ServerItems, List<Pair<String, Nbt>>> =
    mapOf(
        OLD_SERVER to
            onEveryRelease +
            listOf("attribute_modifiers" to record("modifiers" to list()), "enchantments" to record("levels" to record())),
        MIDDLE_SERVER to sinceTooltipDisplay,
        LATE_SERVER to sinceTooltipDisplay + listOf("swing_animation" to record(), "use_effects" to record()),
        NEW_SERVER to
            sinceTooltipDisplay +
            listOf("attack_animation" to record(), "interact_animation" to record(), "use_effects" to record()),
    )

/** What a server gives an item type by itself. Whether a type has a usual value only the server can tell. */
val TypeDefaultsTest by testSuite {
    test("each default the carriers share with other items has its value among the usual ones") {
        for ((server, shared) in sharedDefaults) {
            withClue(server.version) {
                val defaults = ItemTranslator(server).read(stack("paper", *shared.toTypedArray())).components.own()

                defaults.size shouldBe shared.size
                defaults - USUAL_DEFAULTS.toSet() shouldBe emptySet()
            }
        }
    }
}
