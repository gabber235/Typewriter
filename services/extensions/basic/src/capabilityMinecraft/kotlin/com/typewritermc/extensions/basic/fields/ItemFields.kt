package com.typewritermc.extensions.basic.fields

import com.typewritermc.authoring.BoundPath
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/**
 * Asks the server [protagonist] is on for an exact copy of what they hold in their main hand, to save in [into]. The copy says
 * what the stack changes of its type, so the server that makes it gives its own defaults for the rest.
 */
@TypewriterType(id = "8a50cf4cf73d4c51b76888692587f10c")
data class UseHeldItem(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<MinecraftItem>,
) : Event

/** As [UseHeldItem], for their other hand. */
@TypewriterType(id = "790363f5646a45fba47ce43e0ccf6964")
data class UseOffhandItem(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<MinecraftItem>,
) : Event

/**
 * As [UseHeldItem], with everything the server gives the type of the item written out. The item then stays exactly this on
 * every server, whatever defaults it has or gets later.
 */
@TypewriterType(id = "d5e72295df3825f7b2efa1e38b3feea6")
data class UseHeldItemWithDefaults(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<MinecraftItem>,
) : Event

/** As [UseHeldItemWithDefaults], for their other hand. */
@TypewriterType(id = "dc3a24d3c9ab3bfec1413670b16f3ed1")
data class UseOffhandItemWithDefaults(
    val protagonist: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<MinecraftItem>,
) : Event

class UseHeldItemInPanel : ExposedEvent<UseHeldItem> by panelUsersMay(UseHeldItem::class)

class UseOffhandItemInPanel : ExposedEvent<UseOffhandItem> by panelUsersMay(UseOffhandItem::class)

class UseHeldItemWithDefaultsInPanel : ExposedEvent<UseHeldItemWithDefaults> by panelUsersMay(UseHeldItemWithDefaults::class)

class UseOffhandItemWithDefaultsInPanel : ExposedEvent<UseOffhandItemWithDefaults> by panelUsersMay(UseOffhandItemWithDefaults::class)
