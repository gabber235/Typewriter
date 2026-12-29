package com.typewritermc.engine.paper

import com.typewritermc.engine.audiences.children
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.fireOnJoin
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.audiences.onEnter
import com.typewritermc.engine.audiences.onExit
import com.typewritermc.engine.audiences.triggerAudienceEntry
import com.typewritermc.engine.events.calendarEventEntry
import com.typewritermc.engine.events.cancel
import com.typewritermc.engine.events.cancelableEventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.deadline
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.schedule
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.sequence.actions.LinkDraw
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLink
import com.typewritermc.extensions.basic.entries.sequence.actions.amount
import com.typewritermc.extensions.basic.entries.sequence.actions.changes
import com.typewritermc.extensions.basic.entries.sequence.actions.draw
import com.typewritermc.extensions.basic.entries.sequence.actions.links
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.randomGateEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.refused
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.entries.sequence.events.interval
import com.typewritermc.extensions.basic.entries.sequence.events.intervalEventEntry
import com.typewritermc.extensions.basic.entries.sequence.events.name
import com.typewritermc.extensions.basic.entries.sequence.events.triggers
import com.typewritermc.extensions.basic.events.BlockBreak
import com.typewritermc.extensions.basic.events.BlockBreakDefinition
import com.typewritermc.extensions.basic.events.BlockPlace
import com.typewritermc.extensions.basic.events.BlockPlaceDefinition
import com.typewritermc.extensions.basic.events.InteractBlock
import com.typewritermc.extensions.basic.events.InteractBlockDefinition
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.extensions.basic.time.FixedInterval
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.block
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.RequirementScope
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.integerScalar
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.harness.v1.wire.GameMode
import skirout.harness.v1.wire.KeyboardKey
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.seconds

// Each requirement's content is live on the shared Paper's Realm before its body begins.
val EventRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-E1",
        "a player who joins sees the message a join trigger's linked action sends, computed from a definition",
        content =
            listOf(
                content("e1-join-reward") {
                    val total =
                        pages.staticPage("values") {
                            elements.definition<Int>("total", integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use) {
                                name("total")
                                value(Var.Value(3))
                            }
                        }
                    pages.sequencePage("join") {
                        val reward =
                            elements.simpleMessageActionEntry("reward") {
                                name("reward")
                                message(Var.Computed(boundFormula("\"Reward: \${total}\"", mapOf("total" to total.id.toSkir()))))
                            }
                        elements.eventEntry<PlayerJoin>("joined", PlayerJoinDefinition.id.use()) {
                            name("joined")
                            triggers(listOf(linkTo(reward)))
                        }
                    }
                },
            ),
    ) {
        player.quit()
        player.rejoin()
        eventually(5.seconds) { player sees chat("Reward: 3") }
    }

    requirement(
        "GAME-E2",
        "a block whose break a cancelable event entry cancels stays, and the entry's linked message shows",
        content =
            listOf(
                content("e2-kept-block") {
                    pages.sequencePage("break") {
                        val kept =
                            elements.simpleMessageActionEntry("kept") {
                                name("kept")
                                message(Var.Value("This block stays"))
                            }
                        // Only hay: the copy's book applies to this attempt's player alone, and the condition keeps
                        // the guard to the block the requirement is about.
                        elements.cancelableEventEntry<BlockBreak>("guard", BlockBreakDefinition.id.use()) {
                            name("guard")
                            triggers(listOf(linkTo(kept)))
                            condition(Var.Computed(Formula("event.block.type == minecraft.block.hay_block")))
                            cancel(Var.Value(true))
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.SURVIVAL)
        val hay = probe.block(BlockPos(0, 101, 2), "hay_block")

        player.aimAt(hay)
        player.hold(Button.LEFT, 30.ticks)

        // The client shows its own break at once; a break the server cancelled comes back as the server resends the block.
        eventually(5.seconds) {
            player sees chat("This block stays")
            player sees block(hay).becomes("hay_block")
        }
    }

    requirement(
        "GAME-E3",
        "publishing a cancelable event entry that no longer cancels lets the block break, without a restart, and its message still shows",
        content =
            listOf(
                mutableContent("e3-released-block") { copy ->
                    pages.sequencePage("break") {
                        val noticed =
                            elements.simpleMessageActionEntry("noticed") {
                                name("noticed")
                                message(Var.Value("A break was noticed"))
                            }
                        elements.cancelableEventEntry<BlockBreak>("guard", BlockBreakDefinition.id.use()) {
                            name("guard")
                            triggers(listOf(linkTo(noticed)))
                            cancel(Var.Value(!copy.changed))
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.SURVIVAL)
        val leaves = probe.block(BlockPos(0, 101, 2), "oak_leaves[persistent=true]")
        player.aimAt(leaves)
        player.hold(Button.LEFT, 30.ticks)
        eventually(5.seconds) {
            player sees chat("A break was noticed")
            player sees block(leaves).becomes("oak_leaves")
        }

        content.single().change()

        player.hold(Button.LEFT, 30.ticks)
        eventually(5.seconds) {
            player sees chat("A break was noticed")
            player sees block(leaves).gone()
            // The client shows its own break at once, so the gap alone could be its guess; a break the server still
            // cancelled would come back as the resent block, which this window watches for.
            player.never sees block(leaves).becomes("oak_leaves")
        }
    }

    requirement(
        "GAME-E4",
        "a chat event entry whose condition reads the message sends its linked message only on a matching line",
        content =
            listOf(
                content("e4-heard-hello") {
                    pages.sequencePage("chat") {
                        val heard =
                            elements.simpleMessageActionEntry("heard") {
                                name("heard")
                                message(Var.Value("Hello to you too"))
                            }
                        elements.eventEntry<PlayerChat>("greeting", PlayerChatDefinition.id.use()) {
                            name("greeting")
                            triggers(listOf(linkTo(heard)))
                            condition(Var.Computed(Formula("event.message.contains(\"hello\")")))
                        }
                    }
                },
            ),
    ) {
        player.typeInChat("bye")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) {
            player sees chat("<${player.name}> bye")
            player.never sees chat("Hello to you too")
        }

        player.typeInChat("hello there")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("Hello to you too") }
    }

    requirement(
        "GAME-E5",
        "an interval entry's message repeats while the entry is published, and stops once it is removed, without a restart",
        content =
            listOf(
                mutableContent("e5-interval-beat") { copy ->
                    pages.sequencePage("ticks") {
                        // The keeper stays when the changed form removes the beat. Both go live in one publication with
                        // one interval, so they come due at the same ticks: a beat still running would show beside
                        // the keeper's message.
                        val kept =
                            elements.simpleMessageActionEntry("kept") {
                                name("kept")
                                message(Var.Value("Keeper beat"))
                            }
                        elements.intervalEventEntry("keeper") {
                            name("keeper")
                            triggers(listOf(linkTo(kept)))
                            interval(20)
                        }
                        if (!copy.changed) {
                            val beat =
                                elements.simpleMessageActionEntry("beat") {
                                    name("beat")
                                    message(Var.Value("Interval beat"))
                                }
                            elements.intervalEventEntry("every") {
                                name("every")
                                triggers(listOf(linkTo(beat)))
                                interval(20)
                            }
                        }
                    }
                },
            ),
    ) {
        probe.chat(player, "Watching the interval")
        eventually(5.seconds) { player sees chat("Interval beat") }
        probe.chat(player, "Watching it again")
        eventually(5.seconds) { player sees chat("Interval beat") }

        content.single().change()

        probe.chat(player, "The interval is gone")
        eventually(5.seconds) {
            player sees chat("Keeper beat")
            player.never sees chat("Interval beat")
        }
    }

    requirement(
        "GAME-E6",
        "denying a click on a block also stops the off hand, which places its block on any other click",
        content =
            listOf(
                content("e6-off-hand") {
                    pages.sequencePage("clicks") {
                        val kept =
                            elements.simpleMessageActionEntry("kept") {
                                name("kept")
                                message(Var.Value("Nothing goes here"))
                            }
                        val placed =
                            elements.simpleMessageActionEntry("placed") {
                                name("placed")
                                message(Var.Value("The off hand placed it"))
                            }
                        elements.cancelableEventEntry<InteractBlock>("guard", InteractBlockDefinition.id.use()) {
                            name("guard")
                            triggers(listOf(linkTo(kept)))
                            condition(Var.Computed(Formula("event.type == RightClick and event.block.type == minecraft.block.hay_block")))
                            cancel(Var.Value(true))
                        }
                        elements.cancelableEventEntry<BlockPlace>("noticed", BlockPlaceDefinition.id.use()) {
                            name("noticed")
                            triggers(listOf(linkTo(placed)))
                            condition(Var.Computed(Formula("event.hand == Off and event.item?.stack?.type == minecraft.item.stone")))
                            cancel(Var.Value(false))
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.SURVIVAL)
        probe.give(player, slot = 40, item = "stone")
        player.aimAt(probe.block(BlockPos(0, 101, 2), "hay_block"))

        player.click(Button.RIGHT)
        eventually(5.seconds) {
            player sees chat("Nothing goes here")
            player.never sees chat("The off hand placed it")
        }

        player.aimAt(probe.block(BlockPos(0, 101, 2), "bricks"))
        player.click(Button.RIGHT)
        eventually(5.seconds) { player sees chat("The off hand placed it") }
    }

    requirement(
        "GAME-S1",
        "two block breaks add one coin each, and count the kind of block, before the linked message reads both",
        content =
            listOf(
                content("s1-coins") {
                    val kept = mapOf("coins" to perPlayer, "dug" to keyed("kind" to ScalarKind.TEXT.use) + perPlayer)
                    val names =
                        pages.staticPage("wallet") {
                            kept.mapValues { (name, kept) ->
                                elements
                                    .variable<Any, Int>(name, ScalarKind.UNIT.use, integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use) {
                                        this.name(name)
                                        keys(kept)
                                        holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(0)))
                                    }.id
                                    .toSkir()
                            }
                        }
                    pages.sequencePage("mining") {
                        val balance =
                            elements.simpleMessageActionEntry("balance") {
                                name("balance")
                                message(Var.Computed(boundFormula("\"Coins: \${coins}, hay: \${dug(\"hay\", protagonist)}\"", names)))
                            }
                        elements.cancelableEventEntry<BlockBreak>("mine", BlockBreakDefinition.id.use()) {
                            name("mine")
                            condition(Var.Computed(Formula("event.block.type == minecraft.block.hay_block")))
                            cancel(Var.Value(false))
                            changes(Var.Computed(boundFormula("coins += 1\n\"hay\".dug += 1", names)))
                            triggers(listOf(linkTo(balance)))
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.SURVIVAL)
        for (total in 1..2) {
            val hay = probe.block(BlockPos(0, 101, total + 1), "hay_block")
            player.aimAt(hay)
            player.hold(Button.LEFT, 30.ticks)
            eventually(5.seconds) { player sees chat("Coins: $total, hay: $total") }
        }
    }

    requirement(
        "GAME-S2",
        "a purchase the purse cannot cover tells the player why and gives nothing",
        content =
            listOf(
                content("s2-purse") {
                    val purse =
                        pages.staticPage("wallet") {
                            elements.variable<Protagonist, Int>(
                                "purse",
                                ProtagonistDefinition.id.use(),
                                integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                            ) {
                                keys(perPlayer)
                                name("purse")
                                holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(30)))
                                requirements(listOf(Requirement(Var.Computed(Formula("value >= 0")), Var.Value("Insufficient funds"))))
                            }
                        }
                    val names = mapOf("purse" to purse.id.toSkir())
                    pages.sequencePage("shop") {
                        val sold =
                            elements.simpleMessageActionEntry("sold") {
                                name("sold")
                                message(Var.Computed(boundFormula("\"A sword is yours, ${'$'}{purse} left\"", names)))
                            }
                        elements.eventEntry<PlayerChat>("buy", PlayerChatDefinition.id.use()) {
                            name("buy")
                            condition(Var.Computed(Formula("event.message == \"buy\"")))
                            changes(Var.Computed(boundFormula("purse -= 20", names)))
                            triggers(listOf(linkTo(sold)))
                        }
                    }
                },
            ),
    ) {
        player.typeInChat("buy")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("A sword is yours, 10 left") }

        player.typeInChat("buy")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) {
            player sees chat("Insufficient funds")
            player.never sees chat("A sword is yours, -10 left")
        }
    }

    requirement(
        "GAME-S3",
        "a hunter who reaches a hundred kills gets the trophy the variable event writes and reads it in its message, once",
        content =
            listOf(
                content("s3-hunt") {
                    val stored =
                        pages.staticPage("score") {
                            listOf("kills" to 40, "trophies" to 0).associate { (name, start) ->
                                name to
                                    elements.variable<Protagonist, Int>(
                                        name,
                                        ProtagonistDefinition.id.use(),
                                        integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                                    ) {
                                        keys(perPlayer)
                                        this.name(name)
                                        holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(start)))
                                    }
                            }
                        }
                    val names = stored.mapValues { it.value.id.toSkir() }
                    pages.sequencePage("hunt") {
                        val praise =
                            elements.simpleMessageActionEntry("praise") {
                                name("praise")
                                message(Var.Computed(boundFormula("\"Trophies on the wall: ${'$'}{trophies}\"", names)))
                            }
                        elements.eventEntry<PlayerChat>("hunt", PlayerChatDefinition.id.use()) {
                            name("hunt")
                            condition(Var.Computed(Formula("event.message == \"hunt\"")))
                            changes(Var.Computed(boundFormula("kills += 60", names)))
                        }
                        elements.variableEventEntry<Protagonist, Int>(
                            "hundred",
                            ProtagonistDefinition.id.use(),
                            integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                        ) {
                            name("hundred")
                            variable = stored.getValue("kills")
                            condition(Var.Computed(Formula("previous < 100 and value >= 100")))
                            changes(Var.Computed(boundFormula("trophies += 1", names)))
                            triggers(listOf(linkTo(praise)))
                        }
                        val tally =
                            elements.simpleMessageActionEntry("tally") {
                                name("tally")
                                message(Var.Computed(boundFormula("\"Kills on the board: ${'$'}{kills}\"", names)))
                            }
                        elements.variableEventEntry<Protagonist, Int>(
                            "counted",
                            ProtagonistDefinition.id.use(),
                            integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                        ) {
                            name("counted")
                            variable = stored.getValue("kills")
                            triggers(listOf(linkTo(tally)))
                        }
                    }
                },
            ),
    ) {
        player.typeInChat("hunt")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("Trophies on the wall: 1") }

        player.typeInChat("hunt")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) {
            player sees chat("Kills on the board: 160")
            player.never sees chat("Trophies on the wall: 2")
        }
    }

    requirement(
        "GAME-S4",
        "a customer is told when the smith is done, and collects the order once, also after leaving",
        content =
            listOf(
                content("s4-smith") {
                    val moment = ScalarKind.TIMESTAMP.use.nullable()
                    val stored = linkedMapOf<String, ResourceId>()
                    val forging =
                        pages.staticPage("smithy") {
                            for (name in listOf("shelf", "collected")) {
                                stored[name] =
                                    elements
                                        .variable<Protagonist, Int>(
                                            name,
                                            ProtagonistDefinition.id.use(),
                                            integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                                        ) {
                                            keys(perPlayer)
                                            this.name(name)
                                            holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(0)))
                                        }.id
                                        .toSkir()
                            }
                            elements.variable<Protagonist, Any?>("forging", ProtagonistDefinition.id.use(), moment) {
                                keys(perPlayer)
                                name("forging")
                                holds(oneValue(moment, Var.Value(null)))
                            }
                        }
                    val names = stored + ("forging" to forging.id.toSkir())
                    pages.sequencePage("counter") {
                        elements.eventEntry<PlayerChat>("order", PlayerChatDefinition.id.use()) {
                            name("order")
                            condition(Var.Computed(Formula("event.message == \"order\"")))
                            changes(Var.Computed(boundFormula("forging = now + 1.seconds", names)))
                        }
                        val done =
                            elements.simpleMessageActionEntry("done") {
                                name("done")
                                message(Var.Computed(boundFormula("\"Waiting on the shelf: ${'$'}{shelf}\"", names)))
                            }
                        elements.deadlineEventEntry<Protagonist, Any?>("finished", ProtagonistDefinition.id.use(), moment) {
                            name("finished")
                            variable = forging
                            deadline(Var.Computed(Formula("value")))
                            changes(Var.Computed(boundFormula("forging = null\nshelf += 1", names)))
                            triggers(listOf(linkTo(done)))
                        }
                        val handed =
                            elements.simpleMessageActionEntry("handed") {
                                name("handed")
                                message(Var.Computed(boundFormula("\"Orders collected: ${'$'}{collected}\"", names)))
                            }
                        elements.eventEntry<PlayerChat>("collect", PlayerChatDefinition.id.use()) {
                            name("collect")
                            condition(Var.Computed(Formula("event.message == \"collect\"")))
                            changes(
                                Var.Computed(
                                    boundFormula("require(shelf > 0, \"Nothing is ready\")\nshelf -= 1\ncollected += 1", names),
                                ),
                            )
                            triggers(listOf(linkTo(handed)))
                        }
                    }
                },
            ),
    ) {
        player.typeInChat("order")
        player.press(KeyboardKey.ENTER)
        eventually(10.seconds) { player sees chat("Waiting on the shelf: 1") }

        player.quit()
        player.rejoin()
        player.typeInChat("collect")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("Orders collected: 1") }

        player.typeInChat("collect")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) {
            player sees chat("Nothing is ready")
            player.never sees chat("Orders collected: 2")
        }
    }

    requirement(
        "GAME-S5",
        "a player who does nothing is told each time the offer everyone shares rotates on its schedule",
        content =
            listOf(
                // Shared content stays live for the whole run, and this schedule would then never rest. The changed form
                // slows it down, because the Realm refuses to delete a schedule while one of its moments runs.
                mutableContent("s5-market") { copy ->
                    val names =
                        pages.staticPage("market") {
                            listOf("offer", "sign").associateWith { variable ->
                                elements
                                    .variable<Unit, String>(variable, ScalarKind.UNIT.use, ScalarKind.TEXT.use) {
                                        name(variable)
                                        holds(oneValue(ScalarKind.TEXT.use, Var.Value("bow")))
                                    }.id
                                    .toSkir()
                            }
                        }
                    val told =
                        pages.sequencePage("rotation") {
                            // The schedule is about no player, so its links only pass the offer on to the sign.
                            val written =
                                elements.simpleActionEntry("written") {
                                    name("written")
                                    changes(Var.Computed(boundFormula("sign = offer", names)))
                                }
                            elements.calendarEventEntry("rotate") {
                                name("rotate")
                                schedule(FixedInterval(if (copy.changed) 1.days else 1.seconds))
                                changes(Var.Computed(boundFormula("offer = if (offer == \"bow\") \"sword\" else \"bow\"", names)))
                                triggers(listOf(linkTo(written)))
                            }
                            elements.simpleMessageActionEntry("told") {
                                name("told")
                                message(Var.Computed(boundFormula("\"On sale now: ${'$'}{sign}\"", names)))
                            }
                        }
                    pages.manifestPage("customers") {
                        val reader =
                            elements.triggerAudienceEntry("reader") {
                                name("reader")
                                children = emptySet()
                                onEnter(listOf(linkTo(told)))
                                onExit(listOf(linkTo(told)))
                                fireOnJoin(false)
                            }
                        elements.formulaAudienceEntry("swords") {
                            name("swords")
                            children = setOf(reader)
                            criterion(Var.Computed(boundFormula("sign == \"sword\"", names)))
                        }
                    }
                },
            ),
    ) {
        probe.chat(player, "Watching the market")
        eventually(10.seconds) {
            player sees chat("On sale now: sword")
            player sees chat("On sale now: bow")
        }

        content.single().change()
    }

    requirement(
        "GAME-S6",
        "a spin of the wheel is paid once and gives its prize three times, and one the player cannot pay goes on elsewhere",
        content =
            listOf(
                content("s6-wheel") {
                    val affordable = Var.Computed<Boolean, RequirementScope<Int>>(Formula("value >= 0"))
                    val stored =
                        pages.staticPage("purse") {
                            listOf("coins" to 10, "tickets" to 0).associate { (name, start) ->
                                name to
                                    elements
                                        .variable<Protagonist, Int>(
                                            name,
                                            ProtagonistDefinition.id.use(),
                                            integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                                        ) {
                                            keys(perPlayer)
                                            this.name(name)
                                            holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(start)))
                                            requirements(listOf(Requirement(affordable, Var.Value("Insufficient funds"))))
                                        }.id
                                        .toSkir()
                            }
                        }
                    pages.sequencePage("fair") {
                        val won =
                            elements.simpleMessageActionEntry("won") {
                                name("won")
                                message(Var.Computed(boundFormula("\"Tickets won: ${'$'}{tickets}\"", stored)))
                            }
                        val ticket =
                            elements.simpleActionEntry("ticket") {
                                name("ticket")
                                changes(Var.Computed(boundFormula("tickets += 1", stored)))
                                triggers(listOf(linkTo(won)))
                            }
                        val broke =
                            elements.simpleMessageActionEntry("broke") {
                                name("broke")
                                message(Var.Value("Come back with more coins"))
                            }
                        // Its only link is the only one it can pick, so nothing here is left to chance.
                        val wheel =
                            elements.randomGateEntry("wheel") {
                                name("wheel")
                                links(listOf(WeightedLink(linkTo(ticket))))
                                draw(LinkDraw.Repeated)
                                amount(3)
                                changes(Var.Computed(boundFormula("coins -= 10", stored)))
                                refused(listOf(linkTo(broke)))
                            }
                        elements.eventEntry<PlayerChat>("spin", PlayerChatDefinition.id.use()) {
                            name("spin")
                            condition(Var.Computed(Formula("event.message == \"spin\"")))
                            triggers(listOf(linkTo(wheel)))
                        }
                    }
                },
            ),
    ) {
        player.typeInChat("spin")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) { player sees chat("Tickets won: 3") }

        player.typeInChat("spin")
        player.press(KeyboardKey.ENTER)
        eventually(5.seconds) {
            player sees chat("Come back with more coins")
            player.never sees chat("Insufficient funds")
            player.never sees chat("Tickets won: 6")
        }
    }
}
