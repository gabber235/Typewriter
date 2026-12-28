package com.typewritermc.engine.paper

import com.typewritermc.engine.audiences.children
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.fireOnJoin
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.audiences.onEnter
import com.typewritermc.engine.audiences.onExit
import com.typewritermc.engine.audiences.triggerAudienceEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.sequence.actions.changes
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.playtest.BlockPos
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.Position
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.harness.v1.wire.GameMode
import kotlin.time.Duration.Companion.seconds

val AudienceRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "LIVE-1",
        "falling below a health threshold enters an audience once, and quitting while inside counts neither a leave nor another enter",
        content =
            listOf(
                content("live1-wounded") {
                    val names =
                        pages.staticPage("counters") {
                            listOf("entered", "left").associateWith { counter ->
                                elements
                                    .variable<Protagonist, Int>(
                                        counter,
                                        ProtagonistDefinition.id.use(),
                                        integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                                    ) {
                                        keys(perPlayer)
                                        name(counter)
                                        holds(oneValue(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use, Var.Value(0)))
                                    }.id
                                    .toSkir()
                            }
                        }
                    val (enter, leave) =
                        pages.sequencePage("reactions") {
                            // An entry links on after its own changes, so the linked message shows the new count.
                            val count =
                                elements.simpleMessageActionEntry("count") {
                                    name("count")
                                    message(Var.Computed(boundFormula("\"In \${entered} out \${left}\"", names)))
                                }
                            listOf("entered", "left").map { counter ->
                                elements.simpleActionEntry(counter) {
                                    name(counter)
                                    changes(Var.Computed(boundFormula("$counter += 1", names)))
                                    triggers(listOf(linkTo(count)))
                                }
                            }
                        }
                    pages.manifestPage("audience") {
                        val reaction =
                            elements.triggerAudienceEntry("reaction") {
                                name("reaction")
                                children = emptySet()
                                onEnter(listOf(linkTo(enter)))
                                onExit(listOf(linkTo(leave)))
                                fireOnJoin(false)
                            }
                        elements.formulaAudienceEntry("wounded") {
                            name("wounded")
                            children = setOf(reaction)
                            criterion(Var.Computed(Formula("health < 15")))
                        }
                    }
                },
            ),
    ) {
        probe.fill(BlockPos(-2, 99, -2), BlockPos(2, 99, 2), "stone")
        probe.gameMode(player, GameMode.SURVIVAL)

        // A fall of seventeen blocks costs fourteen of the twenty health points, which the peaceful server heals within
        // seconds. Whoever has the fifteen points that leave the audience survives it, so falling again at once is safe.
        probe.teleport(player, Position(0.5, 117.0, 0.5))
        eventually(5.seconds) { player sees chat("In 1 out 0") }
        eventually(20.seconds) { player sees chat("In 1 out 1") }

        probe.teleport(player, Position(0.5, 117.0, 0.5))
        eventually(5.seconds) { player sees chat("In 2 out 1") }
        player.quit()
        player.rejoin()

        // The rejoined player is still wounded, so the next count is the leave that healing causes.
        eventually(20.seconds) {
            player sees chat("In 2 out 2")
            player.never sees chat("In 3")
        }
    }
}
