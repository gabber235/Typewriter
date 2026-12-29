package com.typewritermc.engine.paper

import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.richMessageActionEntry
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.playtest.GameCompartment
import com.typewritermc.playtest.chat
import com.typewritermc.playtest.requirement
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import kotlin.time.Duration.Companion.seconds

val RichTextRequirements by testSuite(compartment = { GameCompartment }) {
    requirement(
        "GAME-T1",
        "a player who joins sees a rich message without its tags, while a tag inside a value shows as plain text",
        content =
            listOf(
                content("t1-rich-message") {
                    pages.sequencePage("join") {
                        val welcome =
                            elements.richMessageActionEntry("welcome") {
                                name("welcome")
                                message(Var.Computed(Formula("\"<gold>Aboard: ${'$'}{\"<red>Ann\"}\"")))
                            }
                        elements.eventEntry<PlayerJoin>("joined", PlayerJoinDefinition.id.use()) {
                            name("joined")
                            triggers(listOf(linkTo(welcome)))
                        }
                    }
                },
            ),
    ) {
        player.quit()
        player.rejoin()
        eventually(5.seconds) {
            player sees chat("Aboard: <red>Ann")
            player.never sees chat("<gold>")
        }
    }
}
