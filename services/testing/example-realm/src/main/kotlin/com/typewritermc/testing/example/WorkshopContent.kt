package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.audiences.onEnter
import com.typewritermc.engine.audiences.triggerAudienceEntry
import com.typewritermc.engine.events.calendarEventEntry
import com.typewritermc.engine.events.cancel
import com.typewritermc.engine.events.cancelableEventEntry
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.formula
import com.typewritermc.engine.events.formulaEventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.schedule
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.player.PotionEffect
import com.typewritermc.engine.minecraft.player.ServerName
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.Vec3
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.chapter
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.manifest.during
import com.typewritermc.extensions.basic.entries.manifest.footer
import com.typewritermc.extensions.basic.entries.manifest.header
import com.typewritermc.extensions.basic.entries.manifest.name
import com.typewritermc.extensions.basic.entries.manifest.tabListEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.addPotionEffectActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.amount
import com.typewritermc.extensions.basic.entries.sequence.actions.applyVelocityActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.burnPlayerActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.continueForEachMemberEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.dropItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.duration
import com.typewritermc.extensions.basic.entries.sequence.actions.effect
import com.typewritermc.extensions.basic.entries.sequence.actions.giveItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.item
import com.typewritermc.extensions.basic.entries.sequence.actions.matches
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.removeItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.removeItemFromSlotActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.removePotionEffectActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.richMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.server
import com.typewritermc.extensions.basic.entries.sequence.actions.setItemActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.slot
import com.typewritermc.extensions.basic.entries.sequence.actions.switchServerActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.teleportActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.to
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.entries.sequence.actions.velocity
import com.typewritermc.extensions.basic.entries.sequence.actions.who
import com.typewritermc.extensions.basic.entries.sequence.events.interval
import com.typewritermc.extensions.basic.entries.sequence.events.intervalEventEntry
import com.typewritermc.extensions.basic.entries.sequence.events.name
import com.typewritermc.extensions.basic.entries.sequence.events.triggers
import com.typewritermc.extensions.basic.events.BlockBreak
import com.typewritermc.extensions.basic.events.BlockBreakDefinition
import com.typewritermc.extensions.basic.time.Cron
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.Book
import com.typewritermc.library.book
import com.typewritermc.library.color
import com.typewritermc.library.icon
import com.typewritermc.library.title
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.setup.SetupList
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.time.TimeZone
import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ScalarKind
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private val moment = ScalarKind.TIMESTAMP.use

private val quay = Position(World("minecraft:overworld"), 128.5, 64.0, -40.5, 90f, 0f)

/**
 * The book in which the town tries things out: one page for everything it can give, do, wait for and gather, so each kind
 * of element a creator can make is somewhere in the example.
 */
internal fun SetupList<Book>.workshop() =
    book("workshop") {
        title("The harbour workshop")
        icon(Icon.Iconify("material-symbols:construction"))
        color(Color(0xff6a1b9au))
        val (visits, ready) =
            pages.staticPage("ledger") {
                name("Ledger")
                chapter(HierarchyPath("Shared"))
                val visits =
                    elements.variable<Protagonist, Int>("visits", ProtagonistDefinition.id.use(), wholeNumber) {
                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                        name("visits")
                        keys(perPlayer)
                        holds(oneValue(wholeNumber, Var.Value(0)))
                        handle
                    }
                val ready =
                    elements.variable<Protagonist, Instant>("ready", ProtagonistDefinition.id.use(), moment) {
                        placement = GraphPlacement(x = 0, y = 3, width = 4)
                        name("ferry_ready_at")
                        keys(perPlayer)
                        holds(oneValue(moment, Var.Value(Instant.fromEpochSeconds(0))))
                        handle
                    }
                visits to ready
            }
        pages.sequencePage("gifts") {
            name("Gifts and tolls")
            val lantern = MinecraftItem(ItemType("minecraft:lantern"))
            val message =
                elements.richMessageActionEntry("thanks") {
                    placement = GraphPlacement(x = 20, y = 0, width = 4)
                    name("thanks_for_the_toll")
                    triggers(emptyList())
                    message(Var.Value(RichText("<gold>Thank you.</gold> Mind the <blue>wet planks</blue>.")))
                    handle
                }
            val drop =
                elements.dropItemActionEntry("drop") {
                    placement = GraphPlacement(x = 15, y = 0, width = 4)
                    name("drop_a_spare_lantern")
                    triggers(listOf(linkTo(message)))
                    item(Var.Value(lantern))
                    handle
                }
            val hold =
                elements.setItemActionEntry("hold") {
                    placement = GraphPlacement(x = 15, y = 3, width = 4)
                    name("put_a_lantern_in_the_hand")
                    triggers(emptyList())
                    item(Var.Value(lantern))
                    slot(Var.Value(InventorySlot.MainHand))
                    handle
                }
            val clear =
                elements.removeItemFromSlotActionEntry("clear") {
                    placement = GraphPlacement(x = 10, y = 3, width = 4)
                    name("take_what_is_in_the_hand")
                    triggers(listOf(linkTo(hold)))
                    slot(Var.Value(InventorySlot.MainHand))
                    matches(Formula("true"))
                    handle
                }
            val toll =
                elements.removeItemActionEntry("toll") {
                    placement = GraphPlacement(x = 10, y = 0, width = 4)
                    name("take_two_emeralds")
                    triggers(listOf(linkTo(drop)))
                    matches(Formula("item.stack.type == minecraft.item.emerald"))
                    amount(Var.Value(2))
                    handle
                }
            val give =
                elements.giveItemActionEntry("give") {
                    placement = GraphPlacement(x = 5, y = 0, width = 4)
                    name("give_a_lantern")
                    triggers(listOf(linkTo(toll), linkTo(clear)))
                    item(Var.Value(lantern))
                    handle
                }
            elements.cancelableEventEntry<BlockBreak>("breaks", BlockBreakDefinition.id.use()) {
                placement = GraphPlacement(x = 0, y = 0, width = 4)
                name("breaks_the_lamp")
                triggers(listOf(linkTo(give)))
                cancel(Var.Value(true))
            }
        }
        pages.sequencePage("crossing") {
            name("The crossing")
            val leave =
                elements.switchServerActionEntry("leave") {
                    placement = GraphPlacement(x = 25, y = 0, width = 4)
                    name("sail_to_the_islands")
                    triggers(emptyList())
                    server(Var.Value(ServerName("islands")))
                    handle
                }
            val wave =
                elements.applyVelocityActionEntry("wave") {
                    placement = GraphPlacement(x = 20, y = 0, width = 4)
                    name("a_wave_lifts_the_boat")
                    triggers(listOf(linkTo(leave)))
                    velocity(Var.Value(Vec3(0.0, 0.8, 0.4)))
                    handle
                }
            val dry =
                elements.removePotionEffectActionEntry("dry") {
                    placement = GraphPlacement(x = 15, y = 3, width = 4)
                    name("breathe_like_before")
                    triggers(emptyList())
                    effect(Var.Value(PotionEffectType("minecraft:water_breathing")))
                    handle
                }
            val dive =
                elements.addPotionEffectActionEntry("dive") {
                    placement = GraphPlacement(x = 10, y = 3, width = 4)
                    name("breathe_under_water")
                    triggers(listOf(linkTo(dry)))
                    effect(Var.Value(PotionEffect(PotionEffectType("minecraft:water_breathing"), duration = 90.seconds)))
                    handle
                }
            val torch =
                elements.burnPlayerActionEntry("torch") {
                    placement = GraphPlacement(x = 15, y = 0, width = 4)
                    name("too_close_to_the_torch")
                    triggers(listOf(linkTo(wave)))
                    duration(Var.Value(3.seconds))
                    handle
                }
            val board =
                elements.teleportActionEntry("board") {
                    placement = GraphPlacement(x = 5, y = 0, width = 4)
                    name("step_on_board")
                    triggers(listOf(linkTo(torch), linkTo(dive)))
                    to(Var.Value(quay))
                    handle
                }
            elements.deadlineEventEntry<Protagonist, Instant>("departs", ProtagonistDefinition.id.use(), moment) {
                placement = GraphPlacement(x = 0, y = 0, width = 4)
                name("ferry_departs")
                variable = ready
                triggers(listOf(linkTo(board)))
            }
        }
        val rounds =
            pages.sequencePage("rounds") {
                name("Rounds of the watch")
                val call =
                    elements.simpleMessageActionEntry("call") {
                        placement = GraphPlacement(x = 5, y = 3, width = 4)
                        name("all_is_well")
                        triggers(emptyList())
                        message(Var.Value("All is well in the harbour."))
                        handle
                    }
                elements.intervalEventEntry("patrol") {
                    placement = GraphPlacement(x = 0, y = 0, width = 4)
                    name("every_minute")
                    interval(1200)
                    triggers(listOf(linkTo(call)))
                }
                // A calendar has no player, so what it starts cannot speak to one.
                val stalls =
                    elements.simpleActionEntry("stalls") {
                        placement = GraphPlacement(x = 5, y = 6, width = 4)
                        name("stalls_open")
                        triggers(emptyList())
                        handle
                    }
                elements.calendarEventEntry("market") {
                    placement = GraphPlacement(x = 0, y = 3, width = 4)
                    name("market_morning")
                    schedule(Cron("0 8 * * 6", TimeZone("Europe/Amsterdam")))
                    triggers(listOf(linkTo(stalls)))
                }
                elements.formulaEventEntry("regular") {
                    placement = GraphPlacement(x = 0, y = 6, width = 4)
                    name("becomes_a_regular")
                    formula(Var.Computed(boundFormula("visits >= 10", mapOf("visits" to visits.id.toSkir()))))
                    triggers(listOf(linkTo(call)))
                }
                val greeting =
                    elements.simpleMessageActionEntry("greeting") {
                        placement = GraphPlacement(x = 10, y = 9, width = 4)
                        name("the_watch_knows_you")
                        triggers(emptyList())
                        message(Var.Value("The watch nods. You have been here before."))
                        handle
                    }
                val each =
                    elements.continueForEachMemberEntry("each") {
                        placement = GraphPlacement(x = 5, y = 9, width = 4)
                        name("greet_everyone_who_came")
                        who(Var.Computed(Formula("[protagonist]")))
                        triggers(listOf(linkTo(greeting)))
                        handle
                    }
                elements.variableEventEntry<Protagonist, Int>("visited", ProtagonistDefinition.id.use(), wholeNumber) {
                    placement = GraphPlacement(x = 0, y = 9, width = 4)
                    name("visits_changed")
                    variable = visits
                    triggers(listOf(linkTo(each)))
                }
                call
            }
        pages.manifestPage("watchers") {
            name("Who is where")
            val regulars =
                elements.formulaAudienceEntry("regulars") {
                    placement = GraphPlacement(x = 5, y = 0, width = 4)
                    name("regulars")
                    criterion(Var.Computed(boundFormula("visits >= 10", mapOf("visits" to visits.id.toSkir()))))
                    handle
                }
            elements.overrideEntry<Int>("guest", wholeNumber) {
                placement = GraphPlacement(x = 0, y = 3, width = 4)
                name("guests_of_the_fair")
                variable = visits
                during(Var.Value(true))
                result(Var.Computed(Formula("value + 5")))
            }
            elements.tabListEntry("tabs") {
                placement = GraphPlacement(x = 0, y = 6, width = 4)
                name("harbour_list")
                during(Var.Value(true))
                header(Var.Value(RichText("<gold>The harbour</gold>")))
                footer(Var.Value(RichText("Mind the <blue>wet planks</blue>")))
            }
            elements.triggerAudienceEntry("harbour") {
                placement = GraphPlacement(x = 0, y = 0, width = 4)
                name("in_the_harbour")
                children = setOf(regulars)
                onEnter(listOf(linkTo(rounds)))
            }
        }
        handle
    }
