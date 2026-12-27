package com.typewritermc.extensions.basic.fields

import com.typewritermc.authoring.BoundPath
import com.typewritermc.engine.minecraft.space.BlockFormulas.block
import com.typewritermc.engine.minecraft.space.BlockFormulas.center
import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.Rotation
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

// Events a presentation sends to fill a field with a place from the game. Each fills exactly the type it names.

/** Asks the server [protagonist] is on for where they stand and look, to save in [into]. */
@TypewriterType(id = "a78eba1702054b6ca254719e8975af4a")
data class UsePosition(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Position>,
) : Event

/** As [UsePosition], in the middle of the block they stand in, at the same height. */
@TypewriterType(id = "8d76faf9516245339dc3542823f60ad6")
data class UseCentredPosition(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Position>,
) : Event

/** Asks for the top of the block [protagonist] looks at, facing as they do, to save in [into]. */
@TypewriterType(id = "e965453d85654e85914a1088b196d61e")
data class UseTargetedTop(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Position>,
) : Event

/** Asks the server [protagonist] is on for the point they stand at, to save in [into]. */
@TypewriterType(id = "4e2150ffd75d4d2eb531abdac004c0f9")
data class UseLocation(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Location>,
) : Event

/** Asks for the middle of the block [protagonist] looks at, to save in [into]. */
@TypewriterType(id = "180f7e13744f4bbdbd1762411bae509e")
data class UseTargetedCentre(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Location>,
) : Event

/** Asks for the block [protagonist] looks at, to save in [into]. */
@TypewriterType(id = "0cfc77b8d81b4b019aa9f68e68e3bef4")
data class UseTargetedBlock(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<BlockLocation>,
) : Event

/** Asks for the block the feet of [protagonist] are in, to save in [into]. */
@TypewriterType(id = "38871f2d22534b30936b4a429857f955")
data class UseBlockAtFeet(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<BlockLocation>,
) : Event

/** Asks for the way [protagonist] looks, to save in [into]. */
@TypewriterType(id = "b33b830c8ef64e238cf4590d523959b0")
data class UseRotation(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Rotation>,
) : Event

class UsePositionInPanel : ExposedEvent<UsePosition> by panelUsersMay(UsePosition::class)

class UseCentredPositionInPanel : ExposedEvent<UseCentredPosition> by panelUsersMay(UseCentredPosition::class)

class UseTargetedTopInPanel : ExposedEvent<UseTargetedTop> by panelUsersMay(UseTargetedTop::class)

class UseLocationInPanel : ExposedEvent<UseLocation> by panelUsersMay(UseLocation::class)

class UseTargetedCentreInPanel : ExposedEvent<UseTargetedCentre> by panelUsersMay(UseTargetedCentre::class)

class UseTargetedBlockInPanel : ExposedEvent<UseTargetedBlock> by panelUsersMay(UseTargetedBlock::class)

class UseBlockAtFeetInPanel : ExposedEvent<UseBlockAtFeet> by panelUsersMay(UseBlockAtFeet::class)

class UseRotationInPanel : ExposedEvent<UseRotation> by panelUsersMay(UseRotation::class)

/** This position in the middle of the block it lies in, at the same height and with the same facing. */
val Position.centred: Position get() = block.center.let { withVector(it.x, y, it.z) }
