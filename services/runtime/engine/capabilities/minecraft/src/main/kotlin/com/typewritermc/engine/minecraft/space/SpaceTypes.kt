package com.typewritermc.engine.minecraft.space

import com.typewritermc.types.TypewriterType

// Space has three parts: a world, a vector and a rotation. Each combination with a real use is one exact type, so a
// field asks for what it needs and nothing in it is optional. The part interfaces let one function serve every type
// that has the part. A field uses one as its type only where every value with the part will do, as a teleport takes any
// WorldPoint.

/** A value in a [world]. */
@TypewriterType(id = IN_WORLD_TYPE_ID)
sealed interface InWorld {
    val world: World

    /** This value in another [world]. An implementation returns its own type, which formulas rely on. */
    fun withWorld(world: World): InWorld
}

/** A value with a point or an offset in blocks: [x] grows to the east, [y] up and [z] to the south. */
@TypewriterType(id = HAS_VECTOR_TYPE_ID)
sealed interface HasVector {
    val x: Double
    val y: Double
    val z: Double

    /** This value at another vector. An implementation returns its own type, which formulas rely on. */
    fun withVector(
        x: Double,
        y: Double,
        z: Double,
    ): HasVector
}

/**
 * A value that faces somewhere, in degrees as Minecraft counts them: [yaw] 0 is south, 90 west, 180 north and -90 east,
 * and [pitch] runs from -90, straight up, to 90, straight down.
 */
@TypewriterType(id = HAS_ROTATION_TYPE_ID)
sealed interface HasRotation {
    val yaw: Float
    val pitch: Float

    /** This value facing elsewhere. An implementation returns its own type, which formulas rely on. */
    fun withRotation(
        yaw: Float,
        pitch: Float,
    ): HasRotation
}

/** A value on the block grid. */
@TypewriterType(id = HAS_BLOCK_TYPE_ID)
sealed interface HasBlock {
    val x: Int
    val y: Int
    val z: Int

    /** This value at another block. An implementation returns its own type, which formulas rely on. */
    fun withBlock(
        x: Int,
        y: Int,
        z: Int,
    ): HasBlock
}

/** A point in a world, with or without a facing. Two of them in different worlds have no distance. */
@TypewriterType(id = WORLD_POINT_TYPE_ID)
sealed interface WorldPoint :
    InWorld,
    HasVector

/** A velocity, an offset, or a point where the world does not matter. */
@TypewriterType(id = VEC3_TYPE_ID)
data class Vec3(
    override val x: Double,
    override val y: Double,
    override val z: Double,
) : HasVector {
    init {
        requireFinite(x, y, z)
    }

    override fun withVector(
        x: Double,
        y: Double,
        z: Double,
    ): Vec3 = Vec3(x, y, z)
}

/** A whole number of blocks: an offset, or a block where the world does not matter. */
@TypewriterType(id = BLOCK_VEC_TYPE_ID)
data class BlockVec(
    override val x: Int,
    override val y: Int,
    override val z: Int,
) : HasBlock {
    override fun withBlock(
        x: Int,
        y: Int,
        z: Int,
    ): BlockVec = BlockVec(x, y, z)
}

/** A direction to look in. */
@TypewriterType(id = ROTATION_TYPE_ID)
data class Rotation(
    override val yaw: Float,
    override val pitch: Float,
) : HasRotation {
    init {
        requireFinite(yaw, pitch)
    }

    override fun withRotation(
        yaw: Float,
        pitch: Float,
    ): Rotation = Rotation(yaw, pitch)
}

/** A point and a facing, without a world. */
@TypewriterType(id = POSE_TYPE_ID)
data class Pose(
    override val x: Double,
    override val y: Double,
    override val z: Double,
    override val yaw: Float,
    override val pitch: Float,
) : HasVector,
    HasRotation {
    init {
        requireFinite(x, y, z)
        requireFinite(yaw, pitch)
    }

    override fun withVector(
        x: Double,
        y: Double,
        z: Double,
    ): Pose = copy(x = x, y = y, z = z)

    override fun withRotation(
        yaw: Float,
        pitch: Float,
    ): Pose = copy(yaw = yaw, pitch = pitch)
}

/** A point in a world, for what has no facing, such as a particle or a sound. */
@TypewriterType(id = LOCATION_TYPE_ID)
data class Location(
    override val world: World,
    override val x: Double,
    override val y: Double,
    override val z: Double,
) : WorldPoint {
    init {
        requireFinite(x, y, z)
    }

    override fun withWorld(world: World): Location = copy(world = world)

    override fun withVector(
        x: Double,
        y: Double,
        z: Double,
    ): Location = copy(x = x, y = y, z = z)
}

/** A block in a world. */
@TypewriterType(id = BLOCK_LOCATION_TYPE_ID)
data class BlockLocation(
    override val world: World,
    override val x: Int,
    override val y: Int,
    override val z: Int,
) : InWorld,
    HasBlock {
    override fun withWorld(world: World): BlockLocation = copy(world = world)

    override fun withBlock(
        x: Int,
        y: Int,
        z: Int,
    ): BlockLocation = copy(x = x, y = y, z = z)
}

/** Where somebody stands and which way they look: a landing, or the place of an NPC. */
@TypewriterType(id = POSITION_TYPE_ID)
data class Position(
    override val world: World,
    override val x: Double,
    override val y: Double,
    override val z: Double,
    override val yaw: Float,
    override val pitch: Float,
) : WorldPoint,
    HasRotation {
    init {
        requireFinite(x, y, z)
        requireFinite(yaw, pitch)
    }

    override fun withWorld(world: World): Position = copy(world = world)

    override fun withVector(
        x: Double,
        y: Double,
        z: Double,
    ): Position = copy(x = x, y = y, z = z)

    override fun withRotation(
        yaw: Float,
        pitch: Float,
    ): Position = copy(yaw = yaw, pitch = pitch)
}

/** One of the six sides of a block, in Minecraft's order. */
@TypewriterType(id = DIRECTION_TYPE_ID)
enum class Direction { Down, Up, North, South, West, East }

private fun requireFinite(
    x: Double,
    y: Double,
    z: Double,
) = require(x.isFinite() && y.isFinite() && z.isFinite()) { "A coordinate must be finite." }

private fun requireFinite(
    yaw: Float,
    pitch: Float,
) = require(yaw.isFinite() && pitch.isFinite()) { "Yaw and pitch must be finite." }

const val IN_WORLD_TYPE_ID = "01a2ad5b29a2749497370d8417378577"
const val HAS_VECTOR_TYPE_ID = "01a2ad5b29bb7c308e1a69579444ab42"
const val HAS_ROTATION_TYPE_ID = "01a2ad5b29d679b9bbf009cefd36671c"
const val HAS_BLOCK_TYPE_ID = "01a2ad5b29f27ed3807551a3b020f710"
const val WORLD_POINT_TYPE_ID = "01a2ad5b2a0a75d3a6f1fb5b43642db9"
const val VEC3_TYPE_ID = "01a2ad5b2a27790992d9562403e98172"
const val BLOCK_VEC_TYPE_ID = "01a2ad5b2a417d35bd9ccacb525b19c1"
const val ROTATION_TYPE_ID = "01a2ad5b2a5d7bd4a5ac026c65e4c404"
const val POSE_TYPE_ID = "01a2ad5b2a7775b6aa7afe2d079c40ab"
const val LOCATION_TYPE_ID = "01a2ad5b2a917bd4a0a6949231f1d9b2"
const val BLOCK_LOCATION_TYPE_ID = "01a2ad5b2aaa74dea39901f18fb66d12"
const val POSITION_TYPE_ID = "01a2ad5b2ac17f2c9fe1ad6cdb6b3112"
const val DIRECTION_TYPE_ID = "01a2ad5b2ad97637a3fa1ea58930c87c"
