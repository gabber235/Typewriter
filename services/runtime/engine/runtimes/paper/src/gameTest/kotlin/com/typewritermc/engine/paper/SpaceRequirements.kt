package com.typewritermc.engine.paper

import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.formula
import com.typewritermc.engine.events.formulaEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.minecraft.space.Vec3
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.applyVelocityActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.burnPlayerActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.duration
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.teleportActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.to
import com.typewritermc.extensions.basic.entries.sequence.actions.velocity
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.RequirementScope
import com.typewritermc.playtest.camera
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.harness.v1.wire.GameMode
import skirout.harness.v1.wire.KeyboardKey
import kotlin.time.Duration.Companion.seconds

/** A stone floor under the middle of the region and east of it, with the player standing in the middle, facing south. */
internal suspend fun RequirementScope.standOnFloor() {
    probe.fill(BlockPos(-2, 99, -2), BlockPos(10, 99, 4), "stone")
    probe.teleport(player, Position(0.5, 100.0, 0.5))
    probe.gameMode(player, GameMode.SURVIVAL)
}

/** The player types [text] in chat and sends it. */
internal suspend fun RequirementScope.say(text: String) {
    player.typeInChat(text)
    player.press(KeyboardKey.ENTER)
}

// Each attempt plays in a region of its own, so its content names places relative to where the player stands.
val SpaceRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-P1",
        "a teleport moves the player beside where they stood, and the linked message reads the way they face on arrival",
        content =
            listOf(
                content("p1-ferry") {
                    pages.sequencePage("ferry") {
                        val arrived =
                            elements.simpleMessageActionEntry("arrived") {
                                name("arrived")
                                triggers = emptySet()
                                message(Var.Computed(Formula("\"Ashore, facing ${'$'}{rotation.yaw}\"")))
                            }
                        val crossing =
                            elements.teleportActionEntry("crossing") {
                                name("crossing")
                                triggers = setOf(arrived)
                                to(Var.Computed(Formula("position.add(x = 8.0).withYaw(-90.0)")))
                            }
                        elements.eventEntry<PlayerChat>("board", PlayerChatDefinition.id.use()) {
                            name("board")
                            condition(Var.Computed(Formula("event.message == \"board\"")))
                            triggers = setOf(crossing)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        say("board")
        eventually(5.seconds) {
            player sees camera.near(8.5, 0.5, within = 0.5)
            player sees chat("Ashore, facing -90")
        }
    }

    requirement(
        "GAME-P2",
        "a teleport to a world this server does not have tells the player so and starts no links",
        content =
            listOf(
                content("p2-closed-ferry") {
                    pages.sequencePage("ferry") {
                        val arrived =
                            elements.simpleMessageActionEntry("arrived") {
                                name("arrived")
                                triggers = emptySet()
                                message(Var.Value("Welcome ashore"))
                            }
                        val crossing =
                            elements.teleportActionEntry("crossing") {
                                name("crossing")
                                triggers = setOf(arrived)
                                to(Var.Computed(Formula("position.inWorld(world(\"example:sunken\"))")))
                            }
                        elements.eventEntry<PlayerChat>("board", PlayerChatDefinition.id.use()) {
                            name("board")
                            condition(Var.Computed(Formula("event.message == \"board\"")))
                            triggers = setOf(crossing)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        say("board")
        eventually(5.seconds) {
            player sees chat("That place is not on this server.")
            player.never sees chat("Welcome ashore")
        }
    }

    requirement(
        "GAME-P3",
        "a velocity pointing up throws the player into the air and starts the entry's links",
        content =
            listOf(
                content("p3-geyser") {
                    pages.sequencePage("geyser") {
                        val thrown =
                            elements.simpleMessageActionEntry("thrown") {
                                name("thrown")
                                triggers = emptySet()
                                message(Var.Value("Up it goes"))
                            }
                        val geyser =
                            elements.applyVelocityActionEntry("geyser") {
                                name("geyser")
                                triggers = setOf(thrown)
                                velocity(Var.Value(Vec3(0.0, 1.0, 0.0)))
                            }
                        elements.eventEntry<PlayerChat>("step", PlayerChatDefinition.id.use()) {
                            name("step")
                            condition(Var.Computed(Formula("event.message == \"step\"")))
                            triggers = setOf(geyser)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        say("step")
        eventually(5.seconds) {
            player sees camera.rose()
            player sees chat("Up it goes")
        }
    }

    requirement(
        "GAME-P4",
        "a burn hurts the player and starts the entry's links",
        content =
            listOf(
                content("p4-stove") {
                    pages.sequencePage("stove") {
                        val lit =
                            elements.simpleMessageActionEntry("lit") {
                                name("lit")
                                triggers = emptySet()
                                message(Var.Value("The stove is hot"))
                            }
                        val stove =
                            elements.burnPlayerActionEntry("stove") {
                                name("stove")
                                triggers = setOf(lit)
                                duration(Var.Value(5.seconds))
                            }
                        elements.eventEntry<PlayerChat>("touch", PlayerChatDefinition.id.use()) {
                            name("touch")
                            condition(Var.Computed(Formula("event.message == \"touch\"")))
                            triggers = setOf(stove)
                        }
                        val hurt =
                            elements.simpleMessageActionEntry("hurt") {
                                name("hurt")
                                triggers = emptySet()
                                message(Var.Value("That hurts"))
                            }
                        elements.formulaEventEntry("wounded") {
                            name("wounded")
                            formula(Var.Computed(Formula("health < 20")))
                            triggers = setOf(hurt)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        // The peaceful server heals a point every second, as often as fire takes one. When both fall on the same tick, the
        // player never looks hurt, so they stand where nobody heals.
        probe.fill(BlockPos(0, 99, 0), BlockPos(0, 99, 0), "netherrack")
        say("touch")
        eventually(10.seconds) {
            player sees chat("The stove is hot")
            player sees chat("That hurts")
        }
    }

    requirement(
        "GAME-P5",
        "a message reads which block the player looks at and which of its sides",
        content =
            listOf(
                content("p5-sign") {
                    pages.sequencePage("sign") {
                        val seen =
                            elements.simpleMessageActionEntry("seen") {
                                name("seen")
                                triggers = emptySet()
                                message(
                                    Var.Computed(
                                        Formula(
                                            "\"At height ${'$'}{targetBlock.block.y}, from the north ${'$'}{targetBlock.side == North}\"",
                                        ),
                                    ),
                                )
                            }
                        elements.eventEntry<PlayerChat>("look", PlayerChatDefinition.id.use()) {
                            name("look")
                            condition(Var.Computed(Formula("event.message == \"look\"")))
                            triggers = setOf(seen)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        val hay = probe.block(BlockPos(0, 101, 3), "hay_block")
        player.aimAt(hay)
        say("look")
        eventually(5.seconds) { player sees chat("At height 101, from the north true") }
    }

    requirement(
        "GAME-P8",
        "a teleport to a place without a facing leaves the player facing the way they did",
        content =
            listOf(
                content("p8-lift") {
                    pages.sequencePage("lift") {
                        val up =
                            elements.simpleMessageActionEntry("up") {
                                name("up")
                                triggers = emptySet()
                                message(Var.Computed(Formula("\"Up here, facing ${'$'}{rotation.yaw}\"")))
                            }
                        val lift =
                            elements.teleportActionEntry("lift") {
                                name("lift")
                                triggers = setOf(up)
                                to(Var.Computed(Formula("position.location.add(x = 8.0)")))
                            }
                        elements.eventEntry<PlayerChat>("ride", PlayerChatDefinition.id.use()) {
                            name("ride")
                            condition(Var.Computed(Formula("event.message == \"ride\"")))
                            triggers = setOf(lift)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        probe.teleport(player, Position(0.5, 100.0, 0.5, yaw = 90f))
        say("ride")
        eventually(5.seconds) {
            player sees camera.near(8.5, 0.5, within = 0.5)
            player sees chat("Up here, facing 90")
        }
    }

    requirement(
        "GAME-P9",
        "a teleport to a height worked out below the world tells the player so and starts no links",
        content =
            listOf(
                content("p9-shaft") {
                    pages.sequencePage("shaft") {
                        val landed =
                            elements.simpleMessageActionEntry("landed") {
                                name("landed")
                                triggers = emptySet()
                                message(Var.Value("Solid ground"))
                            }
                        val shaft =
                            elements.teleportActionEntry("shaft") {
                                name("shaft")
                                triggers = setOf(landed)
                                to(Var.Computed(Formula("position.withY(position.y - 2000.0)")))
                            }
                        elements.eventEntry<PlayerChat>("dig", PlayerChatDefinition.id.use()) {
                            name("dig")
                            condition(Var.Computed(Formula("event.message == \"dig\"")))
                            triggers = setOf(shaft)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        say("dig")
        eventually(5.seconds) {
            player sees chat("That place is below the world.")
            player.never sees chat("Solid ground")
        }
    }

    requirement(
        "GAME-P10",
        "a teleport that another plugin cancels tells the player so and starts no links",
        content =
            listOf(
                content("p10-vault") {
                    pages.sequencePage("vault") {
                        val inside =
                            elements.simpleMessageActionEntry("inside") {
                                name("inside")
                                triggers = emptySet()
                                message(Var.Value("Inside the vault"))
                            }
                        val vault =
                            elements.teleportActionEntry("vault") {
                                name("vault")
                                triggers = setOf(inside)
                                to(Var.Computed(Formula("position.add(x = 8.0)")))
                            }
                        elements.eventEntry<PlayerChat>("enter", PlayerChatDefinition.id.use()) {
                            name("enter")
                            condition(Var.Computed(Formula("event.message == \"enter\"")))
                            triggers = setOf(vault)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        probe.fill(BlockPos(8, 99, 0), BlockPos(8, 99, 0), "obsidian")
        say("enter")
        eventually(5.seconds) {
            player sees chat("Something stopped the teleport.")
            player.never sees chat("Inside the vault")
        }
    }

    requirement(
        "GAME-P11",
        "a push that another plugin cancels tells the player so and starts no links",
        content =
            listOf(
                content("p11-fan") {
                    pages.sequencePage("fan") {
                        val blown =
                            elements.simpleMessageActionEntry("blown") {
                                name("blown")
                                triggers = emptySet()
                                message(Var.Value("Off you go"))
                            }
                        val fan =
                            elements.applyVelocityActionEntry("fan") {
                                name("fan")
                                triggers = setOf(blown)
                                velocity(Var.Value(Vec3(0.0, 1.0, 0.0)))
                            }
                        elements.eventEntry<PlayerChat>("blow", PlayerChatDefinition.id.use()) {
                            name("blow")
                            condition(Var.Computed(Formula("event.message == \"blow\"")))
                            triggers = setOf(fan)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        probe.fill(BlockPos(0, 99, 0), BlockPos(0, 99, 0), "crying_obsidian")
        say("blow")
        eventually(5.seconds) {
            player sees chat("Something stopped the push.")
            player.never sees chat("Off you go")
        }
    }

    requirement(
        "GAME-P12",
        "a watched target is gone once the player looks away from the block they saw",
        content =
            listOf(
                content("p12-lookout") {
                    pages.sequencePage("lookout") {
                        val found =
                            elements.simpleMessageActionEntry("found") {
                                name("found")
                                triggers = emptySet()
                                message(Var.Value("In sight"))
                            }
                        val lost =
                            elements.simpleMessageActionEntry("lost") {
                                name("lost")
                                triggers = emptySet()
                                message(Var.Value("Out of sight"))
                            }
                        elements.formulaEventEntry("spots") {
                            name("spots")
                            formula(Var.Computed(Formula("targetBlock.orNull?.block?.y == 101")))
                            triggers = setOf(found)
                        }
                        elements.formulaEventEntry("loses") {
                            name("loses")
                            formula(Var.Computed(Formula("targetBlock.orNull == null")))
                            triggers = setOf(lost)
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        // Place it outside the initial line of sight so the turn is what triggers the message.
        val hay = probe.block(BlockPos(3, 101, 0), "hay_block")
        player.aimAt(hay)
        eventually(5.seconds) { player sees chat("In sight") }
        probe.teleport(player, Position(0.5, 100.0, 0.5, yaw = 180f, pitch = -60f))
        eventually(5.seconds) { player sees chat("Out of sight") }
    }
}
