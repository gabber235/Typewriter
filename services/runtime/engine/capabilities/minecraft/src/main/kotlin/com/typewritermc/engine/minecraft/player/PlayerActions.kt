package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.space.Vec3
import com.typewritermc.engine.minecraft.space.WorldPoint
import com.typewritermc.events.OfProtagonist
import kotlin.time.Duration

// What a handler can do to a live player of any Minecraft engine. Each action checks before it changes anything and
// returns once the game answered, so an action entry knows whether to go on or to refuse. An engine runs it on the
// thread that owns the player. What nobody can plan for, such as a chunk that fails to load, is thrown.

/** What an action on a player came to. */
sealed interface ActionResult {
    data object Done : ActionResult

    /** The action had no effect, for the reason in [message], which the player may read. */
    data class Refused(
        val message: String,
    ) : ActionResult
}

/** A live player that can be moved. */
interface CanMove : OfProtagonist {
    /**
     * Moves the player to [to], facing the way it says, or the way they do now when it says none. A place where the game
     * lets nobody stand, such as one below its world, is refused before anything moves.
     */
    suspend fun teleport(to: WorldPoint): ActionResult

    /**
     * Adds [velocity], in blocks per tick, to how the player moves now. Done means that the game sent the push to the
     * player, and a push that something stopped is refused. How far it takes them is up to their own game, for instance
     * when a wall is in the way, and nothing reports that.
     */
    suspend fun push(velocity: Vec3): ActionResult
}

/** A live player that can be set on fire. */
interface CanBurn : OfProtagonist {
    /** Burns the player for [duration] from now, in place of any fire they have. A duration of zero puts it out. */
    suspend fun burn(duration: Duration): ActionResult
}
