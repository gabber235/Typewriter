package com.typewritermc.engine.minecraft.player

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.events.OfProtagonist
import com.typewritermc.expression.literal
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * One status effect as a player gets it: a [type] at a [level], where 1 is the weakest, for a [duration], or without an
 * end when that is null. An [ambient] effect looks like that of a beacon. [particles] and [icon] say what of it shows.
 *
 * It can hold a level or duration no player can have, so that one a formula gives is refused with its [problem] instead of
 * failing the formula. One a creator writes down is an error while they edit.
 */
@TypewriterType(id = POTION_EFFECT_TYPE_ID)
data class PotionEffect(
    val type: PotionEffectType,
    val duration: Duration? = 10.seconds,
    val level: Int = 1,
    val ambient: Boolean = false,
    val particles: Boolean = true,
    val icon: Boolean = true,
)

/** Why no player can have this effect, as a text they may read, or null when they can. */
fun PotionEffect.problem(): String? =
    when {
        level !in 1..MAX_LEVEL -> "A potion effect has level 1 to $MAX_LEVEL, not $level."
        duration != null && !duration.isPositive() -> "A potion effect lasts some time, not $duration."
        else -> null
    }

private const val MAX_LEVEL = 256

/** What a creator starts from when describing an effect, and what they can write in it. */
object PotionEffectAuthoring : Authoring {
    val effect =
        PotionEffectDefinition.rules {
            duration {
                initialize { 10.seconds }
                whenPresent { minimum(1.milliseconds) }
            }
            level {
                initialize { 1 }
                between(1, MAX_LEVEL)
            }
            ambient { initialize { false } }
            particles { initialize { true } }
            icon { initialize { true } }
        }
}

object PotionEffectPresentation : Authoring {
    val potionEffectView =
        PotionEffectDefinition.presentation {
            type { label("Type") }
            duration {
                label("Duration")
                description(literal("Leave this empty for an effect that never wears off on its own."))
            }
            remainingFields()
        }
}

/** A live player that can have potion effects. */
interface HasPotionEffects : OfProtagonist {
    /**
     * Gives the player [effect], in place of a weaker or shorter one of its type. It is also done when they already have
     * it at that level for at least as long. It is refused when they have a stronger one, or when [effect] has a [problem].
     */
    suspend fun addEffect(effect: PotionEffect): ActionResult

    /** Takes every effect of [type] from the player. It is also done when they have none. */
    suspend fun removeEffect(type: PotionEffectType): ActionResult
}

const val POTION_EFFECT_TYPE_ID = "8c3caecb614e4e27915cfdb72a028803"
