package com.typewritermc.engine.minecraft.player

import com.typewritermc.events.OfProtagonist
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.Parameter
import com.typewritermc.game.FOR_A_PLAYER
import com.typewritermc.game.GameValue
import com.typewritermc.game.ownOf
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.stored.Key
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// How the world is for one player: what the game itself says of it, what formulas call it and what an engine can make of it.

/** The weather as a player can see it. The game shows thunder to a whole world only, so to one player it is rain. */
@TypewriterType(id = "e055136fc0824ac9b3690fc7e2530e4d")
enum class Weather { Clear, Rain }

/** The weather of the world [protagonist] is in. It has no value while the player is not on this server. */
@TypewriterType(id = "e28583a4e7494413a4fb4e7abc9b5bdf")
data class OwnWeather(
    @Key val protagonist: Protagonist,
    val value: Weather,
) : Live

/** The time of the world [protagonist] is in, in ticks since its morning. It has no value while the player is not on this server. */
@TypewriterType(id = "236ea494c807471a94fac0656cd05113")
data class OwnTime(
    @Key val protagonist: Protagonist,
    val value: Int,
) : Live

/** How fast [protagonist] walks by themselves. It has no value while the player is not on this server. */
@TypewriterType(id = "d2fed7b39f6c462586d7575093222b4a")
data class OwnWalkSpeed(
    @Key val protagonist: Protagonist,
    val value: Double,
) : Live

/** The weather a player sees. */
@TypewriterType(id = "6099339514904b2386d9c784329a93d5")
@TypewriterDisplay(name = "Weather", description = "Shows clear skies or rain to " +
    "this player alone.", icon = "mdi:weather-pouring", color = "#1E88E5")
data class PlayerWeather(
    override val name: String = "weather",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<Weather> = ownOf("ownWeather"),
) : GameValue

/** The time of day a player sees, in ticks: 0 is the morning, 6000 is noon and 18000 is midnight. */
@TypewriterType(id = "5ba3325e39d44caa848d44627934eaa7")
@TypewriterDisplay(
    name = "Time",
    description = "Sets the time this player sees in ticks. 0 is morning, 6000 is noon and 18000 is midnight.",
    icon = "mdi:clock-outline",
    color = "#F9A825",
)
data class PlayerTime(
    override val name: String = "time",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<Int> = ownOf("ownTime"),
) : GameValue

/** How fast a player walks, before sprinting and potions change it. The game's own speed is 0.1, and at 0 nobody moves. */
@TypewriterType(id = "c7348306267d42e99f6f9a24f8890e8d")
@TypewriterDisplay(
    name = "Walk Speed",
    description = "Sets the player's speed before sprinting or potion effects. Normal walking speed is 0.1.",
    icon = "mdi:walk",
    color = "#43A047",
)
data class PlayerWalkSpeed(
    override val name: String = "walkSpeed",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<Double> = ownOf("ownWalkSpeed"),
) : GameValue

/**
 * A live player for whom the world can be another than it is for everyone else. Nothing of it outlives their visit, and
 * null gives them back what the game itself says.
 */
interface HasOwnWorld : OfProtagonist {
    suspend fun showWeather(weather: Weather?)

    /** Shows the sky as it is at [ticks] of the day, which then stands still. */
    suspend fun showTime(ticks: Int?)

    /** Makes the player walk at [speed]. Sprinting and potions still change that. */
    suspend fun walkAt(speed: Double?)
}
