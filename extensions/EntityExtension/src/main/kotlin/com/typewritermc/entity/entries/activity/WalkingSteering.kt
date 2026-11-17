package com.typewritermc.entity.entries.activity

import com.typewritermc.core.utils.point.Vector
import com.typewritermc.engine.paper.entry.entity.PositionProperty
import kotlin.math.abs

private const val LEVEL_HEAD_DISTANCE_SQUARED = 0.75 * 0.75

/**
 * Computes the smoothed look rotation while walking towards [lookTarget].
 *
 * Path nodes sit at ground level, so when the target is horizontally underneath the entity
 * there is no meaningful direction to face and aiming at it would pitch the head straight
 * down at the ground. In that case the pitch eases back to level and the yaw stays.
 */
internal fun walkingLookRotation(
    location: PositionProperty,
    lookTarget: Vector,
    yawVelocity: Velocity,
    pitchVelocity: Velocity,
    smoothTime: Float = 0.2f,
): Pair<Float, Float> {
    val dx = lookTarget.x - location.x
    val dy = lookTarget.y - location.y
    val dz = lookTarget.z - location.z

    if (dx * dx + dz * dz < LEVEL_HEAD_DISTANCE_SQUARED) {
        return location.yaw to smoothDamp(location.pitch, 0f, pitchVelocity, smoothTime)
    }

    return updateLookDirection(
        LookDirection(location.yaw, location.pitch),
        LookDirection(getLookYaw(dx, dz), getLookPitch(dx, dy, dz)),
        yawVelocity,
        pitchVelocity,
        smoothTime,
    )
}

/**
 * Decides whether the entity may advance past the path node it is currently steering towards.
 *
 * Turning towards the following node is only safe once the entity can walk straight to it, so the node
 * is passed when [isShortcutClear] confirms that. Nodes on walkable ground are checked from within the
 * pass radius, which rounds corners instead of forcing the entity onto every block center. Nodes that
 * [requiresArrival], such as one with a sidestep, are only checked from within the arrival radius.
 *
 * An entity standing on the node, within the on node radius, always advances, because the pathfinder
 * validated the move from that spot. Height is only compared against [maxStepHeight], because the
 * standing height can differ from the node's surface height when the entity rests partly on a
 * neighboring block, and a node further away in height is not passed so jumps finish on the correct block.
 */
internal fun canAdvancePastNode(
    location: PositionProperty,
    nodeTarget: PositionProperty,
    requiresArrival: Boolean,
    maxStepHeight: Double,
    onNodeRadiusSquared: Double,
    arrivalRadiusSquared: Double,
    passRadiusSquared: Double,
    isShortcutClear: () -> Boolean,
): Boolean {
    if (location.world != nodeTarget.world) return false
    if (abs(nodeTarget.y - location.y) > maxStepHeight) return false

    val dx = nodeTarget.x - location.x
    val dz = nodeTarget.z - location.z
    val horizontalDistanceSquared = dx * dx + dz * dz
    if (horizontalDistanceSquared <= onNodeRadiusSquared) return true

    val shortcutRadiusSquared = if (requiresArrival) arrivalRadiusSquared else passRadiusSquared
    if (horizontalDistanceSquared > shortcutRadiusSquared) return false
    return isShortcutClear()
}

/**
 * Adjusts the horizontal walking velocity after the previous move was stopped on one axis.
 *
 * Steering straight at a target that sits behind a block corner pushes the entity into the blocking
 * face, and the movement left along the free axis shrinks with the remaining offset. Next to a block
 * that leaves little room, such as an open trapdoor or a fence, the entity then crawls along the face
 * for seconds. Covering the offset [dx], [dz] on the free axis at full [speed] lines the entity up with
 * the target so it walks past the corner.
 */
internal fun slideAlongBlockedAxis(
    velocityX: Double,
    velocityZ: Double,
    dx: Double,
    dz: Double,
    speed: Double,
    blockedOnX: Boolean,
    blockedOnZ: Boolean,
): Pair<Double, Double> {
    if (blockedOnX == blockedOnZ) return velocityX to velocityZ
    if (blockedOnZ) return dx.coerceIn(-speed, speed) to velocityZ
    return velocityX to dz.coerceIn(-speed, speed)
}
