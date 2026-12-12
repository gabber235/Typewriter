package com.typewritermc.engine.paper

import com.typewritermc.events.Origin
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import org.bukkit.entity.Player

/** A player's protagonist: the Minecraft principal of its UUID. */
val Player.protagonist: Protagonist get() = Protagonist(PrincipalId(PrincipalId.MINECRAFT, uniqueId.toString()))

/**
 * A player's session: a player has one session at a time, named by its UUID, so a rejoin continues it, and the Paper
 * engine keeps it while the player is online.
 */
val Player.session: Session get() = Session(protagonist, SessionId(uniqueId.toString()))

/** What a player caused: its session and its principal. */
val Player.eventOrigin: Origin get() = Origin(session, protagonist.principal)
