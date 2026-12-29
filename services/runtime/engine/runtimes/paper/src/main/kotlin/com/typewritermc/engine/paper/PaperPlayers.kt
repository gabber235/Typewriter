package com.typewritermc.engine.paper

import com.typewritermc.events.Origin
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.minecraftSession
import org.bukkit.entity.Player

/**
 * A player's session: its protagonist is the Minecraft principal of its UUID, and a player has one session at a time,
 * named by its UUID, so a rejoin continues it.
 */
val Player.session: Session get() = minecraftSession(uniqueId)

/** A player's protagonist: the Minecraft principal of its UUID. */
val Player.protagonist: Protagonist get() = session.protagonist

/** The origin of what a player does: its session and its principal. */
val Player.eventOrigin: Origin get() = Origin(session, protagonist.principal)
