package com.typewritermc.extensions.basic.events

import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.events.HasChat
import com.typewritermc.events.Rule
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/** Shows [text] to [player] in chat, wherever the player is connected. */
@TypewriterType(id = SHOW_MESSAGE_TYPE_ID)
data class ShowMessage(
    val player: Protagonist,
    val text: String,
) : Event

/** Lets every member of the organization show a message to a player from the panel. */
class ShowMessageInPanel : ExposedEvent<ShowMessage> {
    override val event = ShowMessage::class

    override suspend fun permits(
        event: ShowMessage,
        request: ActionRequest,
    ): Boolean = request.origin.principal.kind == PrincipalId.USER
}

@Rule
fun ShowMessage.show(chat: HasChat) = chat.send(text)

const val SHOW_MESSAGE_TYPE_ID = "e1a4c1f07c3b4d0b9a5e2f6d8b7c9012"
