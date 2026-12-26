package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.key.KeyKind
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.TypewriterType

/**
 * A world, named by its full namespaced [key] such as `minecraft:overworld`. The key stays the same when a world is
 * copied to another server, unlike its UUID. It says nothing about which servers have the world.
 */
@JvmInline
@TypewriterType(id = WORLD_TYPE_ID)
value class World(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<World>("world", "minecraft:overworld", ::World)
}

@TypewriterFormulaProvider
object WorldFormulas {
    /** `world("overworld")`: the world with this key, in the `minecraft` namespace when the key gives none. */
    fun world(key: String): World = World.of(key)
}

const val WORLD_TYPE_ID = "01a2ad5b29877f98bf42ffc228aeed2c"
