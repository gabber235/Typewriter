package com.typewritermc.extensions.basic.events

import com.typewritermc.authoring.BoundPath
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.events.HasChat
import com.typewritermc.events.Rule
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/** Shows [text] to [protagonist] in chat, wherever the player is connected. */
@TypewriterType(id = SHOW_MESSAGE_TYPE_ID)
data class ShowMessage(
    val protagonist: Protagonist,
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

/** Asks the server [protagonist] is on for the name they play under, to save in [into]. */
@TypewriterType(id = "dc4bf081d3804d24a838a351a266e0c6")
data class UsePlayerName(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<String>,
) : Event

/**
 * Lets every member of the organization read a player's name from the panel, which already lists who is online. Whether
 * they may change the field is for the realm to say.
 */
class UsePlayerNameInPanel : ExposedEvent<UsePlayerName> {
    override val event = UsePlayerName::class

    override suspend fun permits(
        event: UsePlayerName,
        request: ActionRequest,
    ): Boolean = request.origin.principal.kind == PrincipalId.USER
}

@Rule
fun ShowMessage.show(chat: HasChat) = chat.send(text)

const val SHOW_MESSAGE_TYPE_ID = "e1a4c1f07c3b4d0b9a5e2f6d8b7c9012"
