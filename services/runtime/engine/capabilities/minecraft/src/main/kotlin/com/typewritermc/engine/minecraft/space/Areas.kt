package com.typewritermc.engine.minecraft.space

import com.typewritermc.types.TypewriterType

/**
 * A box along the axes, without a world. It holds its lowest sides and not its highest, so boxes that touch never both
 * hold a point, just as every point lies in one block.
 */
@TypewriterType(id = BOX_TYPE_ID)
data class Box(
    val min: Vec3,
    val max: Vec3,
) {
    init {
        require(min.x <= max.x && min.y <= max.y && min.z <= max.z) { "A box needs its smallest corner first." }
    }
}

/** Everything at most [radius] blocks from [center], without a world. */
@TypewriterType(id = SPHERE_TYPE_ID)
data class Sphere(
    val center: Vec3,
    val radius: Double,
) {
    init {
        require(radius.isFinite() && radius >= 0) { "A sphere needs a radius of zero or more." }
    }
}

/** An endless line from [origin] towards [direction], without a world. How long the direction is does not matter. */
@TypewriterType(id = RAY_TYPE_ID)
data class Ray(
    val origin: Vec3,
    val direction: Vec3,
) {
    init {
        require(direction.x != 0.0 || direction.y != 0.0 || direction.z != 0.0) { "A ray needs a direction." }
    }
}

/**
 * Where a ray first meets an area: the [point], its [distance] from the start in blocks, and the [normal], the way the
 * surface faces there. A ray that starts inside the area is there already and meets no surface, so it has no normal.
 */
@TypewriterType(id = RAY_HIT_TYPE_ID)
data class RayHit(
    val point: Vec3,
    val distance: Double,
    val normal: Vec3?,
)

const val BOX_TYPE_ID = "01a2ad5b2b2471b8980bc12d1e26faf4"
const val SPHERE_TYPE_ID = "01a2ad5b2b3b7f04aa68737db4c84201"
const val RAY_TYPE_ID = "01a2ad5b2b537695ba2444596727a847"
const val RAY_HIT_TYPE_ID = "01a2ad5b2b6e7b3ba17356b9a28917d1"
