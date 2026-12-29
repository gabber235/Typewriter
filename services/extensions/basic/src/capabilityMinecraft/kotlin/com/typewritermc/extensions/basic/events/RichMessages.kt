package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.player.HasRichChat
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.events.Rule
import com.typewritermc.extensions.basic.fields.panelUsersMay
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/** Shows [text] to [protagonist] in chat with its colours, clicks and hovers, wherever the player is connected. */
@TypewriterType(id = "33d55611086a401d80bebcad036a7ccc")
data class ShowRichMessage(
    val protagonist: Protagonist,
    val text: RichText,
) : Event

/** Lets every member of the organization show a rich message to a player from the panel. */
class ShowRichMessageInPanel : ExposedEvent<ShowRichMessage> by panelUsersMay(ShowRichMessage::class)

@Rule
fun ShowRichMessage.show(chat: HasRichChat) = chat.send(text)
