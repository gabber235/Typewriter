package com.typewritermc.engine.paper

import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.player.PotionEffect
import com.typewritermc.engine.minecraft.player.ServerName
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.addPotionEffectActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.effect
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.removePotionEffectActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.server
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.switchServerActionEntry
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

val PlayerEffectRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-P6",
        "a weaker or impossible potion effect is refused with its reason, and the weaker works once the stronger is removed",
        content =
            listOf(
                content("p6-alchemist") {
                    pages.sequencePage("alchemist") {
                        val speed = PotionEffectType.of("speed")
                        val strong =
                            elements.simpleMessageActionEntry("strong") {
                                name("strong")
                                triggers = emptySet()
                                message(Var.Value("Strong brew taken"))
                            }
                        val weak =
                            elements.simpleMessageActionEntry("weak") {
                                name("weak")
                                triggers = emptySet()
                                message(Var.Value("Weak brew taken"))
                            }
                        val sober =
                            elements.simpleMessageActionEntry("sober") {
                                name("sober")
                                triggers = emptySet()
                                message(Var.Value("All worn off"))
                            }
                        val drinkStrong =
                            elements.addPotionEffectActionEntry("drinkStrong") {
                                name("drinkStrong")
                                triggers = setOf(strong)
                                effect(Var.Value(PotionEffect(speed, duration = null, level = 2)))
                            }
                        val drinkWeak =
                            elements.addPotionEffectActionEntry("drinkWeak") {
                                name("drinkWeak")
                                triggers = setOf(weak)
                                effect(Var.Value(PotionEffect(speed, duration = 60.seconds, level = 1)))
                            }
                        val drinkHuge =
                            elements.addPotionEffectActionEntry("drinkHuge") {
                                name("drinkHuge")
                                triggers = setOf(strong)
                                effect(
                                    Var.Computed(
                                        Formula(
                                            "PotionEffect(minecraft.potionEffect.speed, duration = null, level = 300, " +
                                                "ambient = false, particles = true, icon = true)",
                                        ),
                                    ),
                                )
                            }
                        val cure =
                            elements.removePotionEffectActionEntry("cure") {
                                name("cure")
                                triggers = setOf(sober)
                                effect(Var.Value(speed))
                            }
                        for ((word, action) in listOf("huge" to drinkHuge, "strong" to drinkStrong, "weak" to drinkWeak, "cure" to cure)) {
                            elements.eventEntry<PlayerChat>("say$word", PlayerChatDefinition.id.use()) {
                                name("say $word")
                                condition(Var.Computed(Formula("event.message == \"$word\"")))
                                triggers = setOf(action)
                            }
                        }
                    }
                },
            ),
    ) {
        say("huge")
        eventually(5.seconds) {
            player sees chat("A potion effect has level 1 to 256, not 300.")
            player.never sees chat("Strong brew taken")
        }
        say("strong")
        eventually(5.seconds) { player sees chat("Strong brew taken") }
        say("weak")
        eventually(5.seconds) {
            player sees chat("You already have a stronger effect of that kind.")
            player.never sees chat("Weak brew taken")
        }
        say("cure")
        eventually(5.seconds) { player sees chat("All worn off") }
        say("weak")
        eventually(5.seconds) { player sees chat("Weak brew taken") }
    }

    requirement(
        "GAME-P7",
        "a switch to another server without a proxy goes on through the refused links alone",
        content =
            listOf(
                content("p7-portal") {
                    pages.sequencePage("portal") {
                        val gone =
                            elements.simpleMessageActionEntry("gone") {
                                name("gone")
                                triggers = emptySet()
                                message(Var.Value("Off you went"))
                            }
                        val shut =
                            elements.simpleMessageActionEntry("shut") {
                                name("shut")
                                triggers = emptySet()
                                message(Var.Value("The portal stays shut"))
                            }
                        val portal =
                            elements.switchServerActionEntry("portal") {
                                name("portal")
                                triggers = setOf(gone)
                                refused = setOf(shut)
                                server(Var.Value(ServerName("lobby")))
                            }
                        elements.eventEntry<PlayerChat>("enter", PlayerChatDefinition.id.use()) {
                            name("enter")
                            condition(Var.Computed(Formula("event.message == \"enter\"")))
                            triggers = setOf(portal)
                        }
                    }
                },
            ),
    ) {
        say("enter")
        eventually(10.seconds) {
            player sees chat("The portal stays shut")
            player.never sees chat("Off you went")
        }
    }

    requirement(
        "GAME-P13",
        "a change to only how a potion effect shows that another plugin cancels tells the player so and starts no links",
        content =
            listOf(
                content("p13-veil") {
                    pages.sequencePage("veil") {
                        val speed = PotionEffectType.of("speed")
                        val swift =
                            elements.simpleMessageActionEntry("swift") {
                                name("swift")
                                triggers = emptySet()
                                message(Var.Value("Swift in plain sight"))
                            }
                        val veiled =
                            elements.simpleMessageActionEntry("veiled") {
                                name("veiled")
                                triggers = emptySet()
                                message(Var.Value("Swift and unseen"))
                            }
                        val hurry =
                            elements.addPotionEffectActionEntry("hurry") {
                                name("hurry")
                                triggers = setOf(swift)
                                effect(Var.Value(PotionEffect(speed, duration = null)))
                            }
                        val hide =
                            elements.addPotionEffectActionEntry("hide") {
                                name("hide")
                                triggers = setOf(veiled)
                                effect(Var.Value(PotionEffect(speed, duration = null, particles = false)))
                            }
                        for ((word, action) in listOf("hurry" to hurry, "hide" to hide)) {
                            elements.eventEntry<PlayerChat>("say$word", PlayerChatDefinition.id.use()) {
                                name("say $word")
                                condition(Var.Computed(Formula("event.message == \"$word\"")))
                                triggers = setOf(action)
                            }
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 2), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        say("hurry")
        eventually(5.seconds) { player sees chat("Swift in plain sight") }
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 2), "gilded_blackstone")
        say("hide")
        eventually(5.seconds) {
            player sees chat("Something stopped the effect.")
            player.never sees chat("Swift and unseen")
        }
    }
}
