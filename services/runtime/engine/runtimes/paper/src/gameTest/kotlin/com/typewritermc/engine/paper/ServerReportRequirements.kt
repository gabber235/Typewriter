package com.typewritermc.engine.paper

import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.minecraft.key.BlockTag
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.EntityTypeTag
import com.typewritermc.engine.minecraft.key.Font
import com.typewritermc.engine.minecraft.key.GameRule
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.server.BlockProperty
import com.typewritermc.engine.minecraft.server.EnchantmentFacts
import com.typewritermc.engine.minecraft.server.GameRuleFacts
import com.typewritermc.engine.minecraft.server.GameRuleValue
import com.typewritermc.engine.minecraft.server.Items
import com.typewritermc.engine.minecraft.server.blockReport
import com.typewritermc.engine.minecraft.server.gameReport
import com.typewritermc.engine.minecraft.server.itemReport
import com.typewritermc.engine.minecraft.server.registryReport
import com.typewritermc.engine.minecraft.server.members
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.wire.KeyboardKey
import kotlin.time.Duration.Companion.seconds

private fun <T> same(
    what: String,
    found: T,
    expected: T,
) = check(found == expected) { "The Realm stores $what as $found, not $expected" }

private fun reportMessage(
    key: String,
    formula: String,
) = listOf(
    content(key) {
        pages.sequencePage("report") {
            val told =
                elements.simpleMessageActionEntry("told") {
                    name("told")
                    message(Var.Computed(Formula(formula)))
                }
            elements.eventEntry<PlayerChat>("asked", PlayerChatDefinition.id.use()) {
                name("asked")
                condition(Var.Computed(Formula("event.message == \"report\"")))
                triggers(listOf(linkTo(told)))
            }
        }
    },
)

// Only a real Paper has these registries. What a report means to a creator is proven below, without one.
val ServerReportRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-K1",
        "a player can ask how many pearls stack using the item facts this Paper sent to the Realm",
        content =
            reportMessage(
                "k1-report",
                "let count = minecraft.item.ender_pearl.maxStack(engine = engine) ?: 0\n" +
                    "\"${'$'}count pearls per stack\"",
            ),
    ) {
        val items = checkNotNull(Items.facts(reported(::itemReport)))
        same(
            "stacks",
            listOf("diamond", "ender_pearl", "diamond_sword").map { items[ItemType.of(it)]?.maxStack },
            listOf(64, 16, 1),
        )

        val blocks = reported(::blockReport).blocks
        val stairs = checkNotNull(blocks[BlockType.of("oak_stairs")]).properties
        same("the names of stairs", stairs.keys, setOf("facing", "half", "shape", "waterlogged"))
        same("the halves of stairs", stairs["half"]?.values?.toSet(), setOf("top", "bottom"))
        same("whether stairs hold water", stairs["waterlogged"]?.default, "false")
        same("the properties of stone", blocks[BlockType.of("stone")]?.properties, emptyMap<String, BlockProperty>())

        val registries = reported(::registryReport)
        same("pigs", "minecraft:pig" in registries.keys.getValue(EntityType.label), true)
        val planks = checkNotNull(registries.itemTags).members().getValue(ItemTag.of("planks"))
        val logs = checkNotNull(registries.blockTags).members().getValue(BlockTag.of("logs"))
        val skeletons = checkNotNull(registries.entityTypeTags).members().getValue(EntityTypeTag.of("skeletons"))
        same("planks", ItemType.of("oak_planks") in planks, true)
        same("logs", BlockType.of("oak_log") in logs, true)
        same("skeletons", EntityType.of("skeleton") in skeletons, true)
        same("sharpness", registries.enchantments?.get(Enchantment.of("sharpness")), EnchantmentFacts(1, 5))
        same(
            "game rules",
            listOf("keep_inventory", "random_tick_speed").map { registries.gameRules?.get(GameRule.of(it)) },
            listOf(GameRuleFacts(GameRuleValue.TrueOrFalse), GameRuleFacts(GameRuleValue.WholeNumber)),
        )
        // A server never sees the resource packs of its players, so it does not claim to have no fonts.
        same("whether it can list fonts", Font.label in registries.keys, false)

        player.typeInChat("report")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("16 pearls per stack") }
    }

    requirement(
        "GAME-K2",
        "a formula running on this Paper reads the release and the world heights this Paper itself reported",
        content =
            reportMessage(
                "k2-report",
                "let end = minecraft.world.overworld.maxHeight(engine = engine)\n" +
                    "if (engine.gameVersion >= minecraft.version.`1.21.4`) " +
                    "{ \"Overworld ends at ${'$'}end\" } else { \"Too old\" }",
            ),
    ) {
        same("whether this Paper runs a release", reported(::gameReport).version != null, true)
        player.typeInChat("report")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("Overworld ends at 320") }
    }
}
