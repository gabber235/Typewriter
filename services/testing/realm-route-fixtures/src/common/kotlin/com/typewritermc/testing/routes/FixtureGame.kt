package com.typewritermc.testing.routes

import com.typewritermc.formula.OneValue
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.game.FOR_A_PLAYER
import com.typewritermc.game.GameValue
import com.typewritermc.game.ownOf
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.stored.Key
import com.typewritermc.types.Type
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.integerScalar
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.IntegerWidth

/** How thick the mist is that the game itself shows [protagonist]. */
@TypewriterType(id = "5a7d0c3e92b14f68a1e4d70f3b86c215")
data class OwnMist(
    @Key val protagonist: Protagonist,
    val value: Int,
) : Live

/** How thick the mist is that a player sees, which overrides can change. */
@TypewriterType(id = "c41e8f27b0d64a93857b2f1ce90ad364")
@TypewriterDisplay(name = "Mist", description = "How thick the mist is", icon = "mdi:weather-fog")
data class FixtureMist(
    override val name: String = "mist",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<Int> = ownOf("ownMist"),
) : GameValue

/** What hangs in one place of the belt of a player, which has several. */
@TypewriterType(id = "8f25d3b6a07c4e1d9b3860e4c7f1a29d")
@TypewriterDisplay(name = "Belt", description = "What hangs in one place of a belt", icon = "mdi:bag-personal")
data class FixtureBelt(
    override val name: String = "belt",
    override val keys: List<Parameter> = FOR_A_PLAYER + Parameter("place", Type(integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use)),
    override val holds: OneValue<Int> = OneValue(Var.Value(0)),
) : GameValue
