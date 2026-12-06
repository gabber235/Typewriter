package com.typewritermc.engine.paper

import com.typewritermc.engine.events.cancelableEventEntry
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.events.IntervalEventEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.events.intervalEventEntry
import com.typewritermc.extensions.basic.events.BlockBreak
import com.typewritermc.extensions.basic.events.BlockBreakDefinition
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.library
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.Button
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Players
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.WorkHung
import com.typewritermc.playtest.block
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.playtest.ticks
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.setup.SetupHandle
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.GameMode
import skirout.harness.v1.wire.KeyboardKey

// The shared Paper's engine runs before any requirement here claims a player: the pool lends no player of a
// Paper before its first rollout is active.
val EventRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-E1",
        "a player who joins sees the message a join trigger's linked action sends",
        content =
            listOf(
                content("e1-join-reward") { copy ->
                    library {
                        books.attemptBook(copy) {
                            val total =
                                pages.staticPage("values") {
                                    elements.definition<Int>("total", integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use) {
                                        name = "total"
                                        value = Var.Value(3)
                                    }
                                }
                            pages.sequencePage("join") {
                                val reward =
                                    elements.simpleMessageActionEntry("reward") {
                                        name = "reward"
                                        triggers = emptySet()
                                        message = Var.Computed(boundFormula("\"Reward: \${total}\"", mapOf("total" to total.id.toSkir())))
                                    }
                                elements.eventEntry<PlayerJoin>("joined", PlayerJoinDefinition.id.use()) {
                                    name = "joined"
                                    triggers = setOf(reward)
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        player.quit()
        player.rejoin()
        within(20.ticks) { player sees chat("Reward: 3") }
    }

    requirement(
        "GAME-E2",
        "a block whose break a cancelable event entry cancels stays, and the entry's linked message shows",
        content =
            listOf(
                content("e2-kept-block") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("break") {
                                val kept =
                                    elements.simpleMessageActionEntry("kept") {
                                        name = "kept"
                                        triggers = emptySet()
                                        message = Var.Value("This block stays")
                                    }
                                elements.cancelableEventEntry<BlockBreak>("guard", BlockBreakDefinition.id.use()) {
                                    name = "guard"
                                    triggers = setOf(kept)
                                    cancel = Var.Value(true)
                                }
                            }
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
        player.hold(Button.LEFT, 20.ticks)

        within(30.ticks) {
            player sees chat("This block stays")
            player sees block(leaves).becomes("oak_leaves")
        }
    }

    requirement(
        "GAME-E3",
        "publishing a cancelable event entry that no longer cancels lets the block break, without a restart, and its message still shows",
        content =
            listOf(
                content("e3-released-block") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("break") {
                                val noticed =
                                    elements.simpleMessageActionEntry("noticed") {
                                        name = "noticed"
                                        triggers = emptySet()
                                        message = Var.Value("A break was noticed")
                                    }
                                elements.cancelableEventEntry<BlockBreak>("guard", BlockBreakDefinition.id.use()) {
                                    name = "guard"
                                    triggers = setOf(noticed)
                                    cancel = Var.Value(!copy.changed)
                                }
                            }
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
        player.hold(Button.LEFT, 20.ticks)
        within(30.ticks) {
            player sees chat("A break was noticed")
            player sees block(leaves).becomes("oak_leaves")
        }

        content.single().change()

        player.hold(Button.LEFT, 20.ticks)
        within(30.ticks) {
            player sees chat("A break was noticed")
            player sees block(leaves).gone()
            // The client shows its own break at once; a break the server cancelled comes back as the server resends the
            // block. Watching the whole window for that return proves the gap is the server's, not the client's guess.
            player.never sees block(leaves).becomes("oak_leaves")
        }
    }

    requirement(
        "GAME-E4",
        "a chat event entry whose condition reads the message sends its linked message only on a matching line",
        content =
            listOf(
                content("e4-heard-hello") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("chat") {
                                val heard =
                                    elements.simpleMessageActionEntry("heard") {
                                        name = "heard"
                                        triggers = emptySet()
                                        message = Var.Value("Hello to you too")
                                    }
                                elements.eventEntry<PlayerChat>("greeting", PlayerChatDefinition.id.use()) {
                                    name = "greeting"
                                    triggers = setOf(heard)
                                    condition = Var.Computed(Formula("event.message.contains(\"hello\")"))
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 8), "stone")
        probe.teleport(player, Position(0.5, 100.0, 0.5))
        probe.gameMode(player, GameMode.CREATIVE)

        player.typeInChat("bye")
        player.press(KeyboardKey.ENTER)
        within(20.ticks) {
            player sees chat("<${player.name}> bye")
            player.never sees chat("Hello to you too")
        }

        player.typeInChat("hello there")
        player.press(KeyboardKey.ENTER)
        within(20.ticks) { player sees chat("Hello to you too") }
    }

    requirement(
        "GAME-E5",
        "an interval entry's linked message repeats about every 20 ticks while the entry is published, and stops once it is removed, without a restart",
        content =
            listOf(
                content("e5-interval-beat") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("ticks") {
                                val beat =
                                    elements.simpleMessageActionEntry("beat") {
                                        name = "beat"
                                        triggers = emptySet()
                                        message = Var.Value("Interval beat")
                                    }
                                elements.intervalEventEntry("every") {
                                    name = "every"
                                    triggers = setOf(beat)
                                    interval = 20
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        // The interval counts from the tick its content went live after, which the first window counts from too.
        within(25.ticks) { player sees chat("Interval beat") }

        // The beats keep their phase from the content tick, so the cadence counts from it too, with no stimulus in between:
        // a probe would mark a tick the beats know nothing of. Three beats by the third interval, never a fourth.
        within(70.ticks) {
            player sees chat("Interval beat", times = 3)
            player.never sees chat("Interval beat", times = 4)
        }

        content.single().remove()
        probe.chat(player, "The interval is gone")
        within(80.ticks) {
            player sees chat("The interval is gone")
            // One beat may already be on its way when the entry goes.
            player.never sees chat("Interval beat", times = 2)
        }
    }

    requirement(
        "GAME-H1",
        "a chain the engine runs for a player's chat line ends before the next tick, so its message shows at the same tick at every pace",
        content =
            listOf(
                content("h1-held-reply") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("chat") {
                                val reply =
                                    elements.simpleMessageActionEntry("reply") {
                                        name = "reply"
                                        triggers = emptySet()
                                        message = Var.Value("Held reply")
                                    }
                                elements.eventEntry<PlayerChat>("ping", PlayerChatDefinition.id.use()) {
                                    name = "ping"
                                    triggers = setOf(reply)
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        // The window holds at one tick at 5 ms and at 50 ms between ticks only while the engine's chain work holds the
        // ticks; the game suite's pacing gate fails a window that holds at another tick at another pace.
        player.typeInChat("ping")
        player.press(KeyboardKey.ENTER)
        within(10.ticks) { player sees chat("Held reply") }
    }

    requirement(
        "GAME-F1",
        "content an attempt writes already runs on its Paper when the body begins: an interval entry of one tick beats at once",
        content =
            listOf(
                content("f1-live-beat") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("ticks") {
                                val beat =
                                    elements.simpleMessageActionEntry("beat") {
                                        name = "beat"
                                        triggers = emptySet()
                                        message = Var.Value("Live beat")
                                    }
                                elements.intervalEventEntry("every") {
                                    name = "every"
                                    triggers = setOf(beat)
                                    interval = 1
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        // The window counts from the tick the content went live after: a probe in front would move its start.
        within(3.ticks) { player sees chat("Live beat") }
    }

    requirement(
        "GAME-E6",
        "a source the engine opens when it applies content sees the very next tick: on a Paper where no tick source was open, an interval entry of one tick beats at once",
        // Every attempt's content runs on every Paper of the Realm, a Paper of its own too, and each interval entry opens a
        // tick source wherever it runs. Claiming the whole pool starts this attempt only once no other attempt runs, so
        // no other content is live: every attempt removes its content before it frees its players, and a session stops
        // queueing once a removal failed.
        players = Players.wholePool,
        restartsPaper = true,
        content =
            listOf(
                content("e6-first-tick") { copy ->
                    library {
                        books.attemptBook(copy, protagonist = copy.players.first()) {
                            pages.sequencePage("ticks") {
                                val beat =
                                    elements.simpleMessageActionEntry("beat") {
                                        name = "beat"
                                        triggers = emptySet()
                                        message = Var.Value("First tick beat")
                                    }
                                elements.intervalEventEntry("every") {
                                    name = E6_TICKS
                                    triggers = setOf(beat)
                                    interval = 1
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        val acting = players.first()
        // The premise, read where the content lives: no interval entry but this one is saved. Nothing changed the Realm
        // since this content's apply, as no other attempt runs, so none was live before it either.
        val author = StackAuthor.shared()
        val others = author.saved(IntervalEventEntryDefinition.id).filter { it.name != E6_TICKS }
        check(others.isEmpty()) {
            "a tick source was open before this content applied: the interval entries ${others.joinToString { "${it.name} (${it.id})" }} " +
                "are live in publication ${author.selectedPublication()}"
        }

        // The interval's first tick starts its chain, whose linked message the next tick's end sends, which the client
        // holds in the record of the tick after.
        within(3.ticks) { acting sees chat("First tick beat") }
    }

    requirement(
        "GAME-C1",
        "content whose trigger links loop with no wait never goes quiet while it is live: waiting for quiet fails after 20 ticks as hung work naming a hop of the loop",
        demonstrates = Demonstrates.FAILURE,
        content =
            listOf(
                content("c1-trigger-cycle") { copy ->
                    library {
                        books.attemptBook(copy) {
                            pages.sequencePage("cycle") {
                                // An edit links only to parts that already exist, and ping and pong link to each other, so
                                // the first edit adds both and the changed form links pong back to ping, closing the loop.
                                val pingId = elements.idOf("ping")
                                val pong =
                                    elements.simpleMessageActionEntry("pong") {
                                        name = "pong"
                                        triggers = if (copy.changed) setOf(SetupHandle<SequenceEntry>(pingId)) else emptySet()
                                        message = Var.Value("Pong")
                                    }
                                val ping =
                                    elements.simpleMessageActionEntry("ping") {
                                        name = "ping"
                                        triggers = setOf(pong)
                                        message = Var.Value("Ping")
                                    }
                                elements.eventEntry<PlayerChat>("start", PlayerChatDefinition.id.use()) {
                                    name = "start"
                                    triggers = setOf(ping)
                                }
                            }
                        }
                    }
                },
            ),
    ) {
        content.single().change()

        player.typeInChat("loop")
        player.press(KeyboardKey.ENTER)
        within(20.ticks) {
            player sees chat("Ping")
            player sees chat("Pong")
        }

        val hung = shouldThrow<WorkHung> { awaitQuiet() }
        // The hop open when the bound ran out: parked between ticks as a chain, or running as an engine task.
        hung.report shouldContain Regex("\"(chain|engine task) (ping|pong)\"")
    }
}

/** The name of the interval entry the first tick requirement writes, which no other requirement's entry carries. */
private const val E6_TICKS = "e6 first tick"
