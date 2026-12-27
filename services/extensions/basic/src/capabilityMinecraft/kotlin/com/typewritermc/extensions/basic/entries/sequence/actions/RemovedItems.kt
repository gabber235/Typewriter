package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.types.TypewriterType

/** How many items an action took from the player. */
@TypewriterType(id = "01a2ae2fe41f770682ca5451517836a6")
data class RemovedItems(
    val count: Int,
)
