package com.typewritermc.engine.paper

import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.minecraft.item.CustomData
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.MinecraftItemDefinition
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.Rarity
import com.typewritermc.engine.minecraft.item.RarityTier
import com.typewritermc.engine.minecraft.item.ShownModel
import com.typewritermc.engine.minecraft.key.ItemModel
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.extensions.basic.entries.sequence.actions.amount
import com.typewritermc.extensions.basic.entries.sequence.actions.giveItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.item
import com.typewritermc.extensions.basic.entries.sequence.actions.matches
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.removeItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.held
import com.typewritermc.playtest.offhand
import com.typewritermc.playtest.requirement
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

/** The number Paper has for the off hand, the last slot an item is taken from. */
private const val OFF_HAND = 40

/**
 * What a copy with its defaults gives: values every paper has beside the tag that makes it a ticket. A server saves only
 * the tag and what the ticket leaves out, so recognising it needs the defaults of this very server.
 */
private val TICKET =
    MinecraftItem(
        ItemType.of("paper"),
        components =
            ItemComponents.Exact(
                setOf(
                    MaxStackSize(64),
                    Rarity(RarityTier.Common),
                    ShownModel(ItemModel.of("paper")),
                    CustomData(Nbt.Compound(mapOf("ticket" to Nbt.Text("ferry")))),
                ),
            ),
    )

private const val IS_DIAMOND = "stack?.type == minecraft.item.diamond"

val InventoryRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-I1",
        "a removal takes its exact amount over several stacks, and takes nothing once too few are left",
        content =
            listOf(
                content("i1-redeem") {
                    pages.sequencePage("redeem") {
                        val redeemed =
                            elements.simpleMessageActionEntry("redeemed") {
                                name("redeemed")
                                triggers = emptySet()
                                message(Var.Value("Five sticks redeemed"))
                            }
                        val payment =
                            elements.removeItemActionEntry("payment") {
                                name("payment")
                                triggers = setOf(redeemed)
                                matches(Formula("item.stack.type == minecraft.item.stick"))
                                amount(Var.Value(5))
                            }
                        elements.eventEntry<PlayerChat>("asked", PlayerChatDefinition.id.use()) {
                            name("asked")
                            condition(Var.Computed(Formula("event.message == \"redeem\"")))
                            triggers = setOf(payment)
                        }
                    }
                },
            ),
    ) {
        probe.give(player, slot = 0, item = "stick", count = 3)
        probe.give(player, slot = OFF_HAND, item = "stick", count = 4)
        probe.selectSlot(player, 0)
        eventually(5.seconds) { player sees held("stick") }

        say("redeem")
        eventually(5.seconds) {
            player sees chat("Five sticks redeemed")
            player sees offhand("stick")
        }

        say("redeem")
        eventually(5.seconds) {
            player sees chat("You do not have enough")
            player sees offhand("stick")
            player.never sees held("stick")
        }
    }

    requirement(
        "GAME-I2",
        "an item a creator gives lands in the player's hand, where a formula recognises it",
        content =
            listOf(
                content("i2-reward") {
                    pages.sequencePage("reward") {
                        val reward =
                            elements.giveItemActionEntry("reward") {
                                name("reward")
                                triggers = emptySet()
                                item(Var.Value(MinecraftItem(ItemType.of("diamond"))))
                            }
                        val admired =
                            elements.simpleMessageActionEntry("admired") {
                                name("admired")
                                triggers = emptySet()
                                message(Var.Value("What a diamond"))
                            }
                        elements.eventEntry<PlayerChat>("asked", PlayerChatDefinition.id.use()) {
                            name("asked")
                            condition(Var.Computed(Formula("event.message == \"reward\"")))
                            triggers = setOf(reward)
                        }
                        elements.eventEntry<PlayerChat>("shown", PlayerChatDefinition.id.use()) {
                            name("shown")
                            condition(Var.Computed(Formula("event.message == \"look\" and hands.main?.$IS_DIAMOND")))
                            triggers = setOf(admired)
                        }
                    }
                },
            ),
    ) {
        probe.selectSlot(player, 0)
        say("reward")
        eventually(5.seconds) { player sees held("diamond") }

        say("look")
        eventually(5.seconds) { player sees chat("What a diamond") }
    }

    requirement(
        "GAME-I3",
        "a ticket written out with its defaults is taken back once, and a paper that looks the same is left alone",
        content =
            listOf(
                content("i3-ticket") {
                    val ticket =
                        pages.staticPage("values") {
                            elements.definition<MinecraftItem>("ticket", MinecraftItemDefinition.id.use()) {
                                name("ticket")
                                value(Var.Value(TICKET))
                            }
                        }
                    pages.sequencePage("ferry") {
                        val issued =
                            elements.simpleMessageActionEntry("issued") {
                                name("issued")
                                triggers = emptySet()
                                message(Var.Value("Ticket issued"))
                            }
                        val aboard =
                            elements.simpleMessageActionEntry("aboard") {
                                name("aboard")
                                triggers = emptySet()
                                message(Var.Value("Welcome aboard"))
                            }
                        val issue =
                            elements.giveItemActionEntry("issue") {
                                name("issue")
                                triggers = setOf(issued)
                                item(Var.Value(TICKET))
                            }
                        val redeem =
                            elements.removeItemActionEntry("redeem") {
                                name("redeem")
                                triggers = setOf(aboard)
                                matches(boundFormula("item.isLike(ticket)", mapOf("ticket" to ticket.id.toSkir())))
                                amount(Var.Value(1))
                            }
                        elements.eventEntry<PlayerChat>("bought", PlayerChatDefinition.id.use()) {
                            name("bought")
                            condition(Var.Computed(Formula("event.message == \"buy\"")))
                            triggers = setOf(issue)
                        }
                        elements.eventEntry<PlayerChat>("boarded", PlayerChatDefinition.id.use()) {
                            name("boarded")
                            condition(Var.Computed(Formula("event.message == \"board\"")))
                            triggers = setOf(redeem)
                        }
                    }
                },
            ),
    ) {
        probe.give(player, slot = 0, item = "paper")
        probe.selectSlot(player, 0)
        eventually(5.seconds) { player sees held("paper") }

        say("buy")
        eventually(5.seconds) { player sees chat("Ticket issued") }

        say("board")
        eventually(5.seconds) { player sees chat("Welcome aboard") }

        say("board")
        eventually(5.seconds) {
            player sees chat("You do not have enough")
            player sees held("paper")
        }
    }
}
