package com.typewritermc.region.entries.event

import com.typewritermc.core.extension.annotations.KeyType
import com.typewritermc.core.interaction.EntryContextKey
import com.typewritermc.core.utils.point.Position
import kotlin.reflect.KClass

/**
 * Context the region event entries add when the region is carried. A normal region sets
 * neither key.
 */
enum class RegionEventContextKeys(override val klass: KClass<*>) : EntryContextKey {
    /** Where the carrier stood when the crossing fired. */
    @KeyType(Position::class)
    CARRIER_POSITION(Position::class),

    @KeyType(String::class)
    CARRIER_NAME(String::class),
}
