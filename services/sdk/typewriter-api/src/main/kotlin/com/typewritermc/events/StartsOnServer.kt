package com.typewritermc.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.identity.Engine
import com.typewritermc.types.TypewriterType

/**
 * An event that can happen without a player, so no server is the one that runs its links: a moment of a schedule, or a
 * change of a variable everyone shares. Its links then start once, on one server. An event of a player starts them on the
 * server that player is on, and leaves these two alone.
 */
interface StartsOnServer : Entry {
    /** The server that runs the links, or null for any one that is on. */
    val server: Engine?

    /** What comes of the links while [server] is off, or without one while every server is. */
    val whenOff: WhenServerOff
}

/** What comes of links whose server is off. */
@TypewriterType(id = "6d95c1d74d414e0f8353e5482082ed5b")
enum class WhenServerOff {
    /** They never start. */
    Skip,

    /** They start when it is on again, once however often the event happened meanwhile. */
    RunOnce,
}

/** A constructor default is not visible to the editor. */
object StartsOnServerAuthoring : Authoring {
    val start =
        StartsOnServerDefinition.rules {
            server { initialize { null } }
            whenOff { initialize { WhenServerOff.Skip } }
        }
}
