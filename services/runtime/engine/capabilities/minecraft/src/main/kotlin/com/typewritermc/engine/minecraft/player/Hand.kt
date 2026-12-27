package com.typewritermc.engine.minecraft.player

import com.typewritermc.types.TypewriterType

/** One of a player's hands: the one with the selected hotbar slot, or the other one. */
@TypewriterType(id = HAND_TYPE_ID)
enum class Hand { Main, Off }

const val HAND_TYPE_ID = "f44a5d8900a646bba6bd22fdb8c984d0"
