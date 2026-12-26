package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.Direction
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.Rotation
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Mirror
import com.typewritermc.types.TypewriterType

/** Where a player stands now and which way they look. It has no value while the player is not on this server. */
typealias PlayerPosition = Mirror<Protagonist, Position>

/** Which way a player looks now. Walking does not change it, so reading it changes less often than their position. */
typealias PlayerRotation = Mirror<Protagonist, Rotation>

/** The block a player looks at now. It has no value while they look at none within reach of the eye. */
typealias PlayerTargetBlock = Mirror<Protagonist, TargetBlock>

/** A [block] somebody looks at, on its [side], and the exact [point] on that side. */
@TypewriterType(id = TARGET_BLOCK_TYPE_ID)
data class TargetBlock(
    val block: BlockLocation,
    val side: Direction,
    val point: Location,
)

const val TARGET_BLOCK_TYPE_ID = "7ff66b7be1d8490988b498553736dbc1"
