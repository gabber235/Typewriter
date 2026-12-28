package com.typewritermc.engine.paper

import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.minecraft.item.CustomData
import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.ItemDefinition
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.MinecraftItemDefinition
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.PositionDefinition
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.views.ChooseTarget
import com.typewritermc.engine.views.RememberedTarget
import com.typewritermc.engine.views.RememberedTargetDefinition
import com.typewritermc.engine.views.ResourcePickedDefinition
import com.typewritermc.events.Event
import com.typewritermc.extensions.basic.entries.sequence.actions.giveItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.item
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.extensions.basic.events.ShowMessage
import com.typewritermc.extensions.basic.fields.UseHeldItem
import com.typewritermc.extensions.basic.fields.UseHeldItemWithDefaults
import com.typewritermc.extensions.basic.fields.UsePosition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.minecraftSession
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Perceivable
import com.typewritermc.playtest.Stimulus
import com.typewritermc.playtest.camera
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.held
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import com.typewritermc.types.ResourceId
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import kotlinx.coroutines.delay
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventOutcome
import skirout.editor.v1.event.FieldEditOutcome
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.view.FollowState
import skirout.harness.v1.wire.KeyboardKey
import skirout.harness.v1.wire.Perception
import java.util.UUID
import kotlin.time.Duration.Companion.seconds
import com.typewritermc.playtest.Position as PlaytestPosition

// What a panel tab does in a player's game, through the stack's broker, its panel engine and the game Paper's engine.
val PanelActionRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-D1",
        "a panel tab runs a message on the player it chose, that player sees the text, and the tab gets the result",
    ) {
        val text = "From the panel ${UUID.randomUUID().toString().take(8)}"
        val event = ShowMessage(minecraftSession(player.uuid).protagonist, text)

        // The tab acts from outside Paper, so this marks where the window on what the player sees begins.
        probe.selectSlot(player, 0)
        val (result, foreign) =
            openPanelTab {
                // The tab must exist before another id proves that only this tab may act.
                emit(event) to emit(event.copy(text = "Never shown"), tab = UUID.randomUUID().toString())
            }

        val destination = (result as? EmitEventResponse.DeliveredWrapper)?.value?.singleOrNull()
        check(destination?.outcome == EventOutcome.DONE) { "the tab got $result" }
        check(destination.sessions.map { it.id.value } == listOf(player.uuid.toString())) { "the message ran for ${destination.sessions}" }
        check(foreign == StackTab.UNKNOWN_TAB) { "a tab that is not open got $foreign" }
        eventually(5.seconds) {
            player sees chat(text)
            player.never sees chat("Never shown")
        }
    }

    requirement(
        "GAME-D2",
        "a pick in the game reaches only the pane that follows the player, from when they accept until they stop",
    ) {
        openPanelTab {
            pane(ResourcePickedDefinition.id) {
                val following = this
                pane(ResourcePickedDefinition.id) {
                    val other = this
                    val invitation = Invitation()
                    probe.selectSlot(player, 0)
                    following.follow(minecraftSession(player.uuid))
                    eventually(5.seconds) { player sees invitation }
                    player.hold(KeyboardKey.LEFT_SHIFT, 5.ticks)

                    player.typeInChat("follow ${invitation.code}")
                    player.press(KeyboardKey.ENTER)
                    following.awaitFollow { it is FollowState.FollowingWrapper }
                    eventually(5.seconds) {
                        player sees chat("now follows what you select")
                        // The answer is for the panel and not for the other players.
                        player.never sees chat("> follow ${invitation.code}")
                    }

                    player.hold(KeyboardKey.LEFT_SHIFT, 5.ticks)
                    following.awaitPicks(1)

                    player.typeInChat("stop following")
                    player.press(KeyboardKey.ENTER)
                    following.awaitFollow { (it as? FollowState.EndedWrapper)?.value?.code == "sharing_stopped" }
                    player.hold(KeyboardKey.LEFT_SHIFT, 5.ticks)
                    delay(1.seconds)

                    check(following.picks.size == 1) { "the following pane got ${following.picks}" }
                    check(other.picks.isEmpty()) { "the pane that follows nobody got ${other.picks}" }
                }
            }
        }
    }

    requirement(
        "GAME-D3",
        "the player an author chose in one tab is remembered for their next tab until they clear it, and nobody else can change it",
        // Engines store values only once their Realm published something.
        content =
            listOf(
                content("d3-published") {
                    pages.staticPage("values") {
                        elements.definition<Int>("published", integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use) {
                            name("published")
                            value(Var.Value(1))
                        }
                    }
                },
            ),
    ) {
        val chosen = minecraftSession(player.uuid).protagonist
        openPanelTab {
            val result = emitAsSelf(ChooseTarget(user, chosen))
            check(result.outcome() == EventOutcome.DONE) { "the choice got $result" }
        }
        openPanelTab {
            pane(RememberedTargetDefinition.id, mapOf("user" to user)) {
                val remembered = awaitValues(RememberedTarget(user, chosen)).single() as RememberedTarget
                val text = "From the next tab ${UUID.randomUUID().toString().take(8)}"
                probe.selectSlot(player, 0)
                val sent = emit(ShowMessage(remembered.target, text))
                check(sent.outcome() == EventOutcome.DONE) { "the message got $sent" }
                eventually(5.seconds) { player sees chat(text) }

                val stranger = Protagonist(PrincipalId(PrincipalId.USER, UUID.randomUUID().toString()))
                val foreign = emitAsSelf(ChooseTarget(stranger, chosen))
                check(foreign == EmitEventResponse.RefusedErrorWrapper(EmitRefusal.NOT_PERMITTED)) {
                    "choosing for somebody else got $foreign"
                }

                val cleared = emitAsSelf(ChooseTarget(user, null))
                check(cleared.outcome() == EventOutcome.DONE) { "clearing got $cleared" }
                awaitValues()
            }
        }
    }

    var landing: ResourceId? = null
    requirement(
        "GAME-D4",
        "a panel tab fills a field of saved content with the place its chosen player stands at",
        content =
            listOf(
                mutableContent("d4-landing") {
                    pages.staticPage("places") {
                        landing =
                            elements
                                .definition<Position>("landing", PositionDefinition.id.use()) {
                                    name("landing")
                                    value(Var.Value(Position(World("minecraft:overworld"), 0.0, 0.0, 0.0, 0f, 0f)))
                                }.id
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-1, 99, -1), BlockPos(1, 99, 1), "stone")
        probe.teleport(player, PlaytestPosition(0.5, 100.0, 0.5))
        eventually(5.seconds) { player sees camera.near(0.5, 0.5, within = 0.1) }

        openPanelTab {
            val field = ValueLocation(resource = checkNotNull(landing).toSkir(), path = ValuePath.root.field("value"))
            val asked = UsePosition(minecraftSession(player.uuid).protagonist, field.takes(PositionDefinition.id.use()))
            val answer = fill(asked)
            check((answer as? EmitEventResponse.EditedWrapper)?.value is FieldEditOutcome.CommittedWrapper) { "the field got $answer" }

            // The attempt plays in a region of its own, so only the place inside the block is known here.
            val filled = saved(field.copy(path = field.path.field("value")), PositionDefinition.id) as Position
            check(filled.y == 100.0 && filled.x.mod(1.0) == 0.5 && filled.z.mod(1.0) == 0.5) { "the Realm saved $filled" }
        }
    }

    var anyItem: ResourceId? = null
    var gameItem: ResourceId? = null
    requirement(
        "GAME-D5",
        "a panel tab copies the ticket its chosen player holds into a field, as it is and with its defaults written out",
        content =
            listOf(
                mutableContent("d5-ticket") {
                    pages.staticPage("items") {
                        anyItem =
                            elements
                                .definition<Item>("any", ItemDefinition.id.use()) {
                                    name("any")
                                    value(Var.Value(MinecraftItem(ItemType.of("bread"))))
                                }.id
                        gameItem =
                            elements
                                .definition<MinecraftItem>("game", MinecraftItemDefinition.id.use()) {
                                    name("game")
                                    value(Var.Value(MinecraftItem(ItemType.of("bread"))))
                                }.id
                    }
                    pages.sequencePage("ferry") {
                        val issue =
                            elements.giveItemActionEntry("issue") {
                                name("issue")
                                item(Var.Value(FERRY_TICKET))
                            }
                        elements.eventEntry<PlayerChat>("bought", PlayerChatDefinition.id.use()) {
                            name("bought")
                            condition(Var.Computed(Formula("event.message == \"ticket\"")))
                            triggers(listOf(linkTo(issue)))
                        }
                    }
                },
            ),
    ) {
        probe.selectSlot(player, 0)
        player.typeInChat("ticket")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees held("paper") }

        openPanelTab {
            val holder = minecraftSession(player.uuid).protagonist

            suspend fun copied(
                into: ResourceId,
                asked: (BoundPath<MinecraftItem>) -> Event,
            ): MinecraftItem {
                val field = ValueLocation(resource = into.toSkir(), path = ValuePath.root.field("value"))
                val answer = fill(asked(field.takes(MinecraftItemDefinition.id.use())))
                check((answer as? EmitEventResponse.EditedWrapper)?.value is FieldEditOutcome.CommittedWrapper) { "the field got $answer" }
                return saved(field.copy(path = field.path.field("value")), MinecraftItemDefinition.id) as MinecraftItem
            }

            val asIs = copied(checkNotNull(anyItem)) { UseHeldItem(holder, it) }
            check(asIs == FERRY_TICKET) { "the Realm saved $asIs" }

            val whole = copied(checkNotNull(gameItem)) { UseHeldItemWithDefaults(holder, it) }
            val components = whole.components
            check(components is ItemComponents.Exact) { "the Realm saved $whole" }
            check(components.own().containsAll(FERRY_TICKET.components.own() + MaxStackSize(64))) { "the Realm saved $whole" }
        }
    }
}

/** A paper only its name and its tag make a ticket. */
internal val FERRY_TICKET =
    MinecraftItem(
        ItemType.of("paper"),
        components =
            ItemComponents.Inherited(
                setOf(
                    CustomName(RichText("<gold>Ferry ticket")),
                    CustomData(Nbt.Compound(mapOf("ticket" to Nbt.Text("ferry")))),
                ),
            ),
    )

/** This field as the place for a value of [type], as a panel names it in an event. */
@OptIn(GeneratedSdkApi::class)
internal fun <Value> ValueLocation.takes(type: TypeUse): BoundPath<Value> = boundPath(this, type)

private fun EmitEventResponse.outcome(): EventOutcome? = (this as? EmitEventResponse.DeliveredWrapper)?.value?.singleOrNull()?.outcome

/** The invitation a player reads in chat, with the [code] it asks them to type. */
private class Invitation : Perceivable {
    override val description = "an invitation to share what they select"
    lateinit var code: String
        private set

    override fun shownIn(
        perception: Perception,
        stimulus: Stimulus,
    ): Boolean {
        val asked = perception.chat.filter { it.sequence > stimulus.sequence }.firstNotNullOfOrNull { CODE.find(it.text) }
        asked?.let { code = it.groupValues[1] }
        return asked != null
    }

    private companion object {
        val CODE = Regex("Type \"follow ([A-Z2-9]{6})\"")
    }
}
