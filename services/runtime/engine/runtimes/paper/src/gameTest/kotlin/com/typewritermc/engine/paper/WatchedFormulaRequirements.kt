package com.typewritermc.engine.paper

import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.formula
import com.typewritermc.engine.events.formulaEventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.default
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.harness.v1.wire.GameMode
import kotlin.time.Duration.Companion.seconds

val WatchedFormulaRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "LIVE-2",
        "an entry whose formula reads the game mode starts each time a player turns creative, and not for joining as creative",
        content =
            listOf(
                content("live2-creative") {
                    val names =
                        pages.staticPage("counters") {
                            val built =
                                elements.variable<Protagonist, Int>(
                                    "built",
                                    ProtagonistDefinition.id.use(),
                                    integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
                                ) {
                                    keys(perPlayer)
                                    name("built")
                                    default(Var.Value(0))
                                }
                            mapOf("built" to built.id.toSkir())
                        }
                    pages.sequencePage("reactions") {
                        val count =
                            elements.simpleMessageActionEntry("count") {
                                name("count")
                                message(Var.Computed(boundFormula("\"Built \${built}\"", names)))
                            }
                        elements.formulaEventEntry("creative") {
                            name("creative")
                            formula(Var.Computed(Formula("gameMode == Creative")))
                            changes(Var.Computed(boundFormula("built += 1", names)))
                            triggers(listOf(linkTo(count)))
                        }
                        val leaving =
                            elements.simpleMessageActionEntry("leaving") {
                                name("leaving")
                                message(Var.Value("Back to survival"))
                            }
                        elements.formulaEventEntry("survival") {
                            name("survival")
                            formula(Var.Computed(Formula("gameMode == Survival")))
                            triggers(listOf(linkTo(leaving)))
                        }
                    }
                },
            ),
    ) {
        probe.gameMode(player, GameMode.SURVIVAL)
        probe.gameMode(player, GameMode.CREATIVE)
        eventually(5.seconds) { player sees chat("Built 1") }

        player.quit()
        player.rejoin()
        probe.gameMode(player, GameMode.CREATIVE)
        probe.gameMode(player, GameMode.SURVIVAL)
        // Only a player who was seen as creative after joining can turn back.
        eventually(5.seconds) { player sees chat("Back to survival") }
        probe.gameMode(player, GameMode.CREATIVE)

        // Had joining as creative counted too, this would be the third.
        eventually(5.seconds) {
            player sees chat("Built 2")
            player.never sees chat("Built 3")
        }
    }
}
