package com.typewritermc.extensions.basic.fields

import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.identity.PrincipalId
import kotlin.reflect.KClass

/**
 * Lets every member of the organization ask a player's server for a value of [event] from the panel, which already lists
 * who is online. Whether they may change the field is for the realm to say.
 */
internal fun <E : Event> panelUsersMay(event: KClass<E>): ExposedEvent<E> =
    // An object rather than a class of its own: an engine finds its parts by class, and builds each through the class
    // that delegates to this.
    object : ExposedEvent<E> {
        override val event = event

        override suspend fun permits(
            event: E,
            request: ActionRequest,
        ): Boolean = request.origin.principal.kind == PrincipalId.USER
    }
