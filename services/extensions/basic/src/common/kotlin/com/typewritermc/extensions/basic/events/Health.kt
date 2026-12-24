package com.typewritermc.extensions.basic.events

import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.stored.Key
import com.typewritermc.types.TypewriterType

/** The health [protagonist] has now, in half hearts. It has no value while the player is not on this server. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a11")
data class Health(
    @Key val protagonist: Protagonist,
    val value: Double,
) : Live
