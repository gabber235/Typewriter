package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.Direction
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.Vec3
import com.typewritermc.engine.minecraft.space.World
import org.bukkit.block.Block
import org.bukkit.block.BlockFace
import org.bukkit.util.Vector
import org.bukkit.Location as BukkitLocation
import org.bukkit.World as BukkitWorld

// Paper's spatial objects as Typewriter's values and back. Both use Minecraft's axes and its yaw and pitch in degrees,
// so only the shape changes. A Paper object can change later or belong to a world that unloads; the value cannot.

val BukkitWorld.typed: World get() = World(key.asString())

val BukkitLocation.position: Position
    get() = positionIn(requireNotNull(world) { "A Paper location without a world is no position." }.typed)

/** These coordinates in [world], with their facing. Paper lets a yaw run past a full turn; this one is between -180 and 180. */
internal fun BukkitLocation.positionIn(world: World): Position = Position(world, x, y, z, BukkitLocation.normalizeYaw(yaw), pitch)

val Block.place: BlockLocation get() = BlockLocation(world.typed, x, y, z)

val Vector.vec3: Vec3 get() = Vec3(x, y, z)

val Vec3.bukkit: Vector get() = Vector(x, y, z)

/** The side of a block this names, or null for a diagonal or for no side at all. */
val BlockFace.side: Direction?
    get() =
        when (this) {
            BlockFace.DOWN -> Direction.Down
            BlockFace.UP -> Direction.Up
            BlockFace.NORTH -> Direction.North
            BlockFace.SOUTH -> Direction.South
            BlockFace.WEST -> Direction.West
            BlockFace.EAST -> Direction.East
            else -> null
        }
