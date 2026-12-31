package com.typewritermc.engine.paper

import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemDefinition
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.player.GameMode
import com.typewritermc.engine.minecraft.player.GameModeDefinition
import com.typewritermc.engine.minecraft.player.PlayedGameModeDefinition
import com.typewritermc.engine.minecraft.player.PlayerHotbarDefinition
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.keys
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.held
import com.typewritermc.playtest.requirement
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.testkit.setup.SetupInput
import com.typewritermc.testkit.setup.inputs
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.integerScalar
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ScalarKind
import kotlin.time.Duration.Companion.seconds
import skirout.harness.v1.wire.GameMode as ProbedGameMode

val OverrideRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-O1",
        "a player gets their own item and game mode back after an override lent them others, also when they left meanwhile",
        content =
            listOf(
                contentAbout("o1-tour", PlayerHotbarDefinition.id, PlayedGameModeDefinition.id) { (hotbar, gameMode) ->
                    val names =
                        pages.staticPage("state") {
                            val touring =
                                elements.variable<Protagonist, Boolean>(
                                    "touring",
                                    ProtagonistDefinition.id.use(),
                                    ScalarKind.BOOLEAN.use,
                                ) {
                                    keys(perPlayer)
                                    name("touring")
                                    holds(oneValue(ScalarKind.BOOLEAN.use, Var.Value(false)))
                                }
                            mapOf("touring" to touring.id.toSkir())
                        }
                    pages.manifestPage("overrides") {
                        elements.overrideEntry<Item?>("guide", ItemDefinition.id.use().nullable()) {
                            name("guide")
                            variable = hotbar.handle
                            val first = SetupInput(hotbar.keys[1], integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(1))
                            keys(inputs(first))
                            during(Var.Computed(boundFormula("touring", names)))
                            result(Var.Value(MinecraftItem(ItemType.of("compass"))))
                        }
                        elements.overrideEntry<GameMode>("careful", GameModeDefinition.id.use()) {
                            name("careful")
                            variable = gameMode.handle
                            during(Var.Computed(boundFormula("touring", names)))
                            result(Var.Value(GameMode.Adventure))
                        }
                    }
                    pages.sequencePage("tour") {
                        listOf("start" to true, "stop" to false).forEach { (word, touring) ->
                            elements.eventEntry<PlayerChat>(word, PlayerChatDefinition.id.use()) {
                                name(word)
                                condition(Var.Computed(Formula("event.message == \"$word\"")))
                                changes(Var.Computed(boundFormula("touring = $touring", names)))
                            }
                        }
                        listOf("Adventure", "Survival").forEach { mode ->
                            val told =
                                elements.simpleMessageActionEntry("told $mode") {
                                    name("told $mode")
                                    message(Var.Value("Playing in $mode"))
                                }
                            elements.eventEntry<PlayerChat>("asked $mode", PlayerChatDefinition.id.use()) {
                                name("asked $mode")
                                condition(Var.Computed(Formula("event.message == \"mode\" and protagonist.gameMode == $mode")))
                                triggers(listOf(linkTo(told)))
                            }
                        }
                    }
                },
            ),
    ) {
        probe.gameMode(player, ProbedGameMode.SURVIVAL)
        probe.give(player, slot = 0, item = "stick", count = 3)
        probe.selectSlot(player, 0)
        eventually(5.seconds) { player sees held("stick") }

        say("start")
        eventually(5.seconds) { player sees held("compass") }
        say("mode")
        eventually(5.seconds) { player sees chat("Playing in Adventure") }

        player.quit()
        player.rejoin()
        eventually(5.seconds) { player sees held("compass") }

        say("stop")
        eventually(5.seconds) { player sees held("stick") }
        say("mode")
        eventually(5.seconds) { player sees chat("Playing in Survival") }
    }

    requirement(
        "GAME-O2",
        "a player who tries to put on a helmet an override lent them keeps it in their hand",
        content =
            listOf(
                contentAbout("o2-helmet", PlayerHotbarDefinition.id) { (hotbar) ->
                    val names =
                        pages.staticPage("state") {
                            val dressing =
                                elements.variable<Protagonist, Boolean>(
                                    "dressing",
                                    ProtagonistDefinition.id.use(),
                                    ScalarKind.BOOLEAN.use,
                                ) {
                                    keys(perPlayer)
                                    name("dressing")
                                    holds(oneValue(ScalarKind.BOOLEAN.use, Var.Value(false)))
                                }
                            mapOf("dressing" to dressing.id.toSkir())
                        }
                    pages.sequencePage("dressing") {
                        elements.eventEntry<PlayerChat>("dress", PlayerChatDefinition.id.use()) {
                            name("dress")
                            condition(Var.Computed(Formula("event.message == \"dress\"")))
                            changes(Var.Computed(boundFormula("dressing = true", names)))
                        }
                    }
                    pages.manifestPage("overrides") {
                        elements.overrideEntry<Item?>("helmet", ItemDefinition.id.use().nullable()) {
                            name("helmet")
                            variable = hotbar.handle
                            val first = SetupInput(hotbar.keys[1], integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(1))
                            keys(inputs(first))
                            during(Var.Computed(boundFormula("dressing", names)))
                            result(Var.Value(MinecraftItem(ItemType.of("diamond_helmet"))))
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        probe.selectSlot(player, 0)
        say("dress")
        eventually(5.seconds) { player sees held("diamond_helmet") }

        player.click(Button.RIGHT)
        // The client puts it on by itself first. By the time a message was typed, the server corrected that.
        say("still here")
        eventually(5.seconds) { player sees held("diamond_helmet") }
    }
}
