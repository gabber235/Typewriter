package com.typewritermc.engine.paper

import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.MinecraftItemDefinition
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.PositionDefinition
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.sequence.actions.changes
import com.typewritermc.extensions.basic.entries.sequence.actions.giveItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.item
import com.typewritermc.extensions.basic.entries.sequence.actions.matches
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.refused
import com.typewritermc.extensions.basic.entries.sequence.actions.removeItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.setItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.slot
import com.typewritermc.extensions.basic.entries.sequence.actions.teleportActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.to
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.events.BlockBreak
import com.typewritermc.extensions.basic.events.BlockBreakDefinition
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.extensions.basic.fields.UsePosition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.minecraftSession
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Perceivable
import com.typewritermc.playtest.Stimulus
import com.typewritermc.playtest.camera
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.held
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.stored.Requirement
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.ResourceId
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.FieldEditOutcome
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.harness.v1.wire.Perception
import kotlin.time.Duration.Companion.seconds
import com.typewritermc.playtest.Position as PlaytestPosition

/** Named as a ferry ticket, without the tag that makes a paper one. */
private val LOOKALIKE =
    MinecraftItem(ItemType.of("paper"), components = ItemComponents.Inherited(setOf(CustomName(RichText("<gold>Ferry ticket")))))

/**
 * The name the game draws above the hotbar for a while once the selected item changes. A name must hold more than what
 * the player typed just before, since the chat's input line is drawn without a name of its own too.
 */
private fun itemName(text: String): Perceivable =
    object : Perceivable {
        override val description = "item name \"$text\""

        override fun shownIn(
            perception: Perception,
            stimulus: Stimulus,
        ) = perception.texts.any { it.element == "other" && text in it.text }
    }

// The ferry as its player lives it. What each action, component and formula does by itself is proven in lower layers.
// The Realm binds the names of a new formula only when it has no reference yet. So a formula that reads what an earlier
// entry of its chain gave binds none of its names here, and leaves them all to the Realm.
val FerryRequirements by testSuite(compartment = { GameCompartment }) {
    var landing: ResourceId? = null
    requirement(
        "GAME-F1",
        "a mined ticket carries a player over once to the landing a creator copied in the game, also renamed, and a lookalike does not",
        content =
            listOf(
                mutableContent("f1-ferry") { copy ->
                    val pier =
                        pages.staticPage("values") {
                            elements.definition<MinecraftItem>("blank", MinecraftItemDefinition.id.use()) {
                                name("blank")
                                value(Var.Value(FERRY_TICKET))
                            }
                            elements.definition<Position>("landing", PositionDefinition.id.use()) {
                                name("landing")
                                value(Var.Value(Position(World("minecraft:overworld"), 0.0, 0.0, 0.0, 0f, 0f)))
                            }
                        }
                    landing = pier.id
                    pages.sequencePage("tickets") {
                        val issue =
                            elements.giveItemActionEntry("issue") {
                                name("issue")
                                // The event is that of `mined`, which links here and so is created later.
                                item(
                                    Var.Computed(
                                        Formula("blank.with(CustomName(\"<gold>Ferry ticket, mined at ${'$'}{event.location.y}\"))"),
                                    ),
                                )
                            }
                        elements.eventEntry<BlockBreak>("mined", BlockBreakDefinition.id.use()) {
                            name("mined")
                            condition(Var.Computed(Formula("event.block.type == minecraft.block.coal_ore")))
                            triggers(listOf(linkTo(issue)))
                        }
                        val rename =
                            elements.setItemActionEntry("rename") {
                                name("rename")
                                item(
                                    Var.Computed(
                                        Formula(
                                            "(hands.main?.stack ?: blank).with(CustomName(\"<aqua>${'$'}{event.message}'s lucky paper\"))",
                                        ),
                                    ),
                                )
                                slot(Var.Value(InventorySlot.MainHand))
                            }
                        elements.eventEntry<PlayerChat>("named", PlayerChatDefinition.id.use()) {
                            name("named")
                            condition(Var.Computed(Formula("event.message.contains(\"Ann\")")))
                            triggers(listOf(linkTo(rename)))
                        }
                        val forgery =
                            elements.giveItemActionEntry("forgery") {
                                name("forgery")
                                item(Var.Value(LOOKALIKE))
                            }
                        elements.eventEntry<PlayerChat>("forged", PlayerChatDefinition.id.use()) {
                            name("forged")
                            condition(Var.Computed(Formula("event.message == \"forge\"")))
                            triggers(listOf(linkTo(forgery)))
                        }
                    }
                    // The ferry opens once its landing was copied, which publishes the copied place with it.
                    if (copy.changed) {
                        pages.sequencePage("crossing") {
                            val ashore =
                                elements.simpleMessageActionEntry("ashore") {
                                    name("ashore")
                                    message(Var.Computed(Formula("\"Ashore, facing ${'$'}{rotation.yaw}\"")))
                                }
                            val crossing =
                                elements.teleportActionEntry("crossing") {
                                    name("crossing")
                                    triggers(listOf(linkTo(ashore)))
                                    to(Var.Computed(boundFormula("landing.withYaw(-90.0)", mapOf("landing" to pier.id.toSkir()))))
                                }
                            val turnedAway =
                                elements.simpleMessageActionEntry("turned-away") {
                                    name("turned_away")
                                    message(Var.Value("No ticket, no crossing"))
                                }
                            val redeem =
                                elements.removeItemActionEntry("redeem") {
                                    name("redeem")
                                    triggers(listOf(linkTo(crossing)))
                                    refused(listOf(linkTo(turnedAway)))
                                    matches(
                                        Formula(
                                            "item.stack.type == minecraft.item.paper and " +
                                                "item.stack.customData?.text(\"ticket\") == \"ferry\"",
                                        ),
                                    )
                                }
                            elements.eventEntry<PlayerChat>("boarded", PlayerChatDefinition.id.use()) {
                                name("boarded")
                                condition(Var.Computed(Formula("event.message == \"board\"")))
                                triggers(listOf(linkTo(redeem)))
                            }
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        // The creator's player looks west on the landing, and the crossing turns whoever arrives east.
        probe.teleport(player, PlaytestPosition(8.5, 100.0, 0.5, yaw = 90f))
        eventually(5.seconds) { player sees camera.near(8.5, 0.5, within = 0.1) }
        openPanelTab {
            val field = ValueLocation(resource = checkNotNull(landing).toSkir(), path = ValuePath.root.field("value"))
            val answer = fill(UsePosition(minecraftSession(player.uuid).protagonist, field.takes(PositionDefinition.id.use())))
            check((answer as? EmitEventResponse.EditedWrapper)?.value is FieldEditOutcome.CommittedWrapper) { "the field got $answer" }
        }
        content.single().change()
        probe.teleport(player, PlaytestPosition(0.5, 100.0, 0.5))

        // The pickaxe takes the first slot, so the lookalike lands in the second and the ticket in the third.
        probe.give(player, slot = 0, item = "iron_pickaxe")
        probe.selectSlot(player, 1)
        say("forge")
        eventually(5.seconds) {
            player sees held("paper")
            player sees itemName("Ferry ticket")
        }
        say("board")
        eventually(5.seconds) {
            player sees chat("No ticket, no crossing")
            player sees held("paper")
            player.never sees chat("Ashore")
            player.never sees camera.near(8.5, 0.5, within = 0.5)
        }

        probe.selectSlot(player, 0)
        player.aimAt(probe.block(BlockPos(0, 101, 3), "coal_ore"))
        player.hold(Button.LEFT, 30.ticks)
        probe.selectSlot(player, 2)
        eventually(5.seconds) {
            player sees held("paper")
            player sees itemName("Ferry ticket, mined at 101")
        }
        say("Captain Ann")
        eventually(5.seconds) { player sees itemName("Captain Ann's lucky paper") }

        say("board")
        eventually(5.seconds) {
            player sees camera.near(8.5, 0.5, within = 0.5)
            player sees chat("Ashore, facing -90")
        }

        // Only the lookalike is left.
        probe.selectSlot(player, 1)
        eventually(5.seconds) { player sees itemName("Ferry ticket") }
        say("board")
        eventually(5.seconds) {
            player sees chat("No ticket, no crossing")
            player sees held("paper")
            player.never sees chat("Ashore")
        }
    }

    requirement(
        "GAME-F2",
        "a paid crossing that another plugin stops tells why and gives the fare back, which then pays for one crossing and no second",
        content =
            listOf(
                content("f2-fare") {
                    val coins =
                        pages.staticPage("purse") {
                            elements.variable<Protagonist, Int>(
                                "coins",
                                ProtagonistDefinition.id.use(),
                                integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                            ) {
                                keys(perPlayer)
                                name("coins")
                                holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(10)))
                                requirements(listOf(Requirement(Var.Computed(Formula("value >= 0")), Var.Value("Insufficient funds"))))
                            }
                        }
                    val names = mapOf("coins" to coins.id.toSkir())
                    pages.sequencePage("ferry") {
                        val ashore =
                            elements.simpleMessageActionEntry("ashore") {
                                name("ashore")
                                message(Var.Computed(boundFormula("\"Ashore, purse ${'$'}{coins}\"", names)))
                            }
                        val told =
                            elements.simpleMessageActionEntry("told") {
                                name("told")
                                // The reason is that of `crossing`, which leads here and so is created later.
                                message(Var.Computed(Formula("\"${'$'}{refusal.message} Purse ${'$'}{coins}\"")))
                            }
                        val refund =
                            elements.simpleActionEntry("refund") {
                                name("refund")
                                triggers(listOf(linkTo(told)))
                                changes(Var.Computed(boundFormula("coins += 10", names)))
                            }
                        val crossing =
                            elements.teleportActionEntry("crossing") {
                                name("crossing")
                                triggers(listOf(linkTo(ashore)))
                                refused(listOf(linkTo(refund)))
                                to(Var.Computed(Formula("position.add(x = 8.0)")))
                            }
                        val broke =
                            elements.simpleMessageActionEntry("broke") {
                                name("broke")
                                message(Var.Value("The fare is ten coins"))
                            }
                        val fare =
                            elements.simpleActionEntry("fare") {
                                name("fare")
                                triggers(listOf(linkTo(crossing)))
                                refused(listOf(linkTo(broke)))
                                changes(Var.Computed(boundFormula("coins -= 10", names)))
                            }
                        elements.eventEntry<PlayerChat>("boarded", PlayerChatDefinition.id.use()) {
                            name("boarded")
                            condition(Var.Computed(Formula("event.message == \"board\"")))
                            triggers(listOf(linkTo(fare)))
                        }
                    }
                },
            ),
    ) {
        standOnFloor()
        probe.fill(BlockPos(8, 99, 0), BlockPos(8, 99, 0), "obsidian")
        say("board")
        eventually(5.seconds) {
            player sees chat("Something stopped the teleport. Purse 10")
            player.never sees chat("Ashore")
            player.never sees camera.near(8.5, 0.5, within = 0.5)
        }

        probe.fill(BlockPos(8, 99, 0), BlockPos(8, 99, 0), "stone")
        say("board")
        eventually(5.seconds) {
            player sees camera.near(8.5, 0.5, within = 0.5)
            player sees chat("Ashore, purse 0")
        }

        say("board")
        eventually(5.seconds) {
            player sees chat("The fare is ten coins")
            player.never sees chat("Ashore")
            player.never sees camera.near(16.5, 0.5, within = 0.5)
        }
    }
}
