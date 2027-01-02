package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.configuration.default
import com.typewritermc.configurations.configured
import com.typewritermc.discovery.Authoring
import com.typewritermc.events.PlayerContext
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import kotlinx.serialization.Contextual

@TypewriterType(id = "08378f14dfbf4d5ba5121ccd462deea0")
@TypewriterDisplay(name = "Message style", description = "Sets the prefix and format for simple " +
    "chat messages.", icon = "flowbite:message-dots-solid")
data class MessageStyle(
    val prefix: Var<String, PlayerContext>,
    @Contextual val format: (prefix: String, message: String) -> String,
)

object MessageAuthoring : Authoring {
    val style = SimpleMessageActionEntryDefinition.configured(MessageStyleDefinition)
    val rules =
        MessageStyleDefinition.rules {
            prefix { default("") }
            format { default(Formula("prefix + message")) }
        }
}
