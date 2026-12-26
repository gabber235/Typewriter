package com.typewritermc.engine.minecraft.item

import com.typewritermc.types.TypewriterType

/**
 * A Minecraft release. Releases order by their numbers, so `26.1` comes after `1.21.11`, and a missing third number is
 * zero. This is not semantic versioning: any release can change what an item holds.
 */
@TypewriterType(id = GAME_VERSION_TYPE_ID)
data class GameVersion(
    val first: Int,
    val second: Int,
    val third: Int = 0,
) : Comparable<GameVersion> {
    override fun compareTo(other: GameVersion): Int =
        compareValuesBy(this, other, GameVersion::first, GameVersion::second, GameVersion::third)

    override fun toString(): String = if (third == 0) "$first.$second" else "$first.$second.$third"

    companion object {
        private val RELEASE = Regex("(\\d+)\\.(\\d+)(?:\\.(\\d+))?")

        /** The release [written] names, such as `1.21.4`. Snapshots and release candidates have no place in the order. */
        fun parse(written: String): GameVersion {
            val numbers =
                RELEASE
                    .matchEntire(written)
                    ?.groupValues
                    ?.drop(1)
                    ?.map { if (it.isEmpty()) 0 else it.toIntOrNull() }
            require(numbers != null && null !in numbers) { "`$written` is not a Minecraft release such as `1.21.4` or `26.3`." }
            val (first, second, third) = numbers.filterNotNull()
            return GameVersion(first, second, third)
        }
    }
}

/** The releases that have something: from [since] on, up to but not including [before], the release that dropped it. */
data class Availability(
    val since: GameVersion,
    val before: GameVersion? = null,
) {
    operator fun contains(version: GameVersion): Boolean = version >= since && (before == null || version < before)
}

/** The oldest release this module describes. What is available since then may be older. */
internal val OLDEST = GameVersion(1, 21, 4)

/** The release that moved hiding a component from the component itself to `tooltip_display`. */
internal val TOOLTIP_DISPLAY_RELEASE = GameVersion(1, 21, 5)

const val GAME_VERSION_TYPE_ID = "01a2ae5c712f79818b1492b4516301dc"
