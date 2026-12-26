package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.VectorFormulas.dot
import com.typewritermc.engine.minecraft.space.VectorFormulas.length
import com.typewritermc.formula.TypewriterFormulaProvider

/** Blocks, their sides and their chunks. A block coordinate counts down below zero, so -0.5 lies in block -1. */
@TypewriterFormulaProvider
object BlockFormulas {
    /** The block this point lies in. */
    val Vec3.block: BlockVec get() = BlockVec(blockCoordinate(x), blockCoordinate(y), blockCoordinate(z))

    /** The block this point lies in. */
    val WorldPoint.block: BlockLocation
        get() = BlockLocation(world, blockCoordinate(x), blockCoordinate(y), blockCoordinate(z))

    /** Only the block coordinates, without a world. */
    val HasBlock.blockVec: BlockVec get() = BlockVec(x, y, z)

    /** The corner with the lowest coordinates; for an offset in blocks, the same offset as a vector. */
    val HasBlock.vector: Vec3 get() = Vec3(x.toDouble(), y.toDouble(), z.toDouble())

    /** The middle of the block, half a block above its floor. To stand on the block, use [topCenter]. */
    val BlockVec.center: Vec3 get() = centerOf(this, height = 0.5)

    /** The middle of the block, half a block above its floor. To stand on the block, use [topCenter]. */
    val BlockLocation.center: Location get() = placed(centerOf(this, height = 0.5))

    /** The middle of the top face, where someone stands on a full block. */
    val BlockVec.topCenter: Vec3 get() = centerOf(this, height = 1.0)

    /** The middle of the top face, where someone stands on a full block. */
    val BlockLocation.topCenter: Location get() = placed(centerOf(this, height = 1.0))

    operator fun BlockVec.plus(offset: BlockVec): BlockVec = shifted(offset.x, offset.y, offset.z)

    operator fun BlockLocation.plus(offset: BlockVec): BlockLocation = shifted(offset.x, offset.y, offset.z)

    operator fun BlockVec.minus(offset: BlockVec): BlockVec = difference(this, offset)

    operator fun BlockLocation.minus(offset: BlockVec): BlockLocation {
        val (x, y, z) = difference(this, offset)
        return withBlock(x, y, z)
    }

    /** The way from [other] to here in blocks, or null across worlds. */
    operator fun BlockLocation.minus(other: BlockLocation): BlockVec? = if (world == other.world) difference(this, other) else null

    /** The block a number of blocks further on one side; below zero goes the other way. */
    fun <T : HasBlock> T.neighbor(
        side: Direction,
        blocks: Int = 1,
    ): T {
        val step = side.offset
        return shifted(Math.multiplyExact(step.x, blocks), Math.multiplyExact(step.y, blocks), Math.multiplyExact(step.z, blocks))
    }

    /** The six blocks that share a side with this one, in the order of [Direction]. */
    val <T : HasBlock> T.neighbors: List<T> get() = Direction.entries.map { neighbor(it) }

    /** The chunk this block lies in, along the x axis. */
    val HasBlock.chunkX: Int get() = Math.floorDiv(x, CHUNK_SIZE)

    /** The chunk this block lies in, along the z axis. */
    val HasBlock.chunkZ: Int get() = Math.floorDiv(z, CHUNK_SIZE)

    /** Where this block lies in its chunk: x and z from 0 to 15, and its own y. */
    val HasBlock.inChunk: BlockVec get() = BlockVec(Math.floorMod(x, CHUNK_SIZE), y, Math.floorMod(z, CHUNK_SIZE))

    /** One block out of this side. */
    val Direction.offset: BlockVec
        get() =
            when (this) {
                Direction.Down -> BlockVec(0, -1, 0)
                Direction.Up -> BlockVec(0, 1, 0)
                Direction.North -> BlockVec(0, 0, -1)
                Direction.South -> BlockVec(0, 0, 1)
                Direction.West -> BlockVec(-1, 0, 0)
                Direction.East -> BlockVec(1, 0, 0)
            }

    /** One block out of this side, as a vector. */
    val Direction.vector: Vec3 get() = offset.vector

    val Direction.opposite: Direction
        get() =
            when (this) {
                Direction.Down -> Direction.Up
                Direction.Up -> Direction.Down
                Direction.North -> Direction.South
                Direction.South -> Direction.North
                Direction.West -> Direction.East
                Direction.East -> Direction.West
            }

    /** The facing that looks this way. */
    val Direction.rotation: Rotation
        get() =
            when (this) {
                Direction.Down -> Rotation(0f, 90f)
                Direction.Up -> Rotation(0f, -90f)
                Direction.North -> Rotation(-180f, 0f)
                Direction.South -> Rotation(0f, 0f)
                Direction.West -> Rotation(90f, 0f)
                Direction.East -> Rotation(-90f, 0f)
            }

    /** The side this direction points to most, the first of [Direction] when two are equal, or null for a zero vector. */
    val Vec3.direction: Direction? get() = if (length == 0.0) null else Direction.entries.maxBy { dot(it.vector) }

    private fun centerOf(
        block: HasBlock,
        height: Double,
    ): Vec3 = Vec3(block.x + 0.5, block.y + height, block.z + 0.5)

    private fun BlockLocation.placed(point: Vec3): Location = Location(world, point.x, point.y, point.z)

    private fun difference(
        to: HasBlock,
        from: HasBlock,
    ): BlockVec = BlockVec(Math.subtractExact(to.x, from.x), Math.subtractExact(to.y, from.y), Math.subtractExact(to.z, from.z))

    private const val CHUNK_SIZE = 16
}
