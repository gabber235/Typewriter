package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.changes
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.book
import com.typewritermc.library.color
import com.typewritermc.library.icon
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.title
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import com.typewritermc.types.use

/** Work that cannot be published yet: formulas that are half written or read what is not there, beside a page that is fine. */
val troubledContent: Setup<*> =
    setup("troubled") {
        library {
            books.book("draft") {
                title("The broken compass")
                icon(Icon.Iconify("material-symbols:explore"))
                color(Color(0xffc62828u))
                pages.sequencePage("fork") {
                    name("The fork in the road")
                    val sign =
                        elements.simpleMessageActionEntry("sign") {
                            placement = GraphPlacement(x = 10, y = 0, width = 4)
                            name("reads_the_sign")
                            triggers(emptyList())
                            message(Var.Computed(Formula("\"The sign points to \${destination}.\"")))
                            handle
                        }
                    val pays =
                        elements.simpleActionEntry("toll") {
                            placement = GraphPlacement(x = 5, y = 0, width = 4)
                            name("pays_the_toll")
                            triggers(listOf(linkTo(sign)))
                            changes(Var.Computed(Formula("coins -=")))
                            handle
                        }
                    elements.eventEntry<PlayerChat>("asks", PlayerChatDefinition.id.use()) {
                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                        name("asks_the_way")
                        condition(Var.Computed(Formula("event.message")))
                        triggers(listOf(linkTo(pays)))
                    }
                }
                pages.sequencePage("rest") {
                    name("A place to rest")
                    elements.simpleMessageActionEntry("fire") {
                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                        name("lights_a_fire")
                        triggers(emptyList())
                        message(Var.Value("The fire crackles."))
                    }
                }
            }
        }
    }
