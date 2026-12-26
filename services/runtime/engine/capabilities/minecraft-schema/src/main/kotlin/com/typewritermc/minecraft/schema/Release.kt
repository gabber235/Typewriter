package com.typewritermc.minecraft.schema

/** A Minecraft release, ordered by its numbers. A missing third number is zero. */
data class Release(
    val first: Int,
    val second: Int,
    val third: Int,
) : Comparable<Release> {
    override fun compareTo(other: Release): Int = compareValuesBy(this, other, Release::first, Release::second, Release::third)

    override fun toString(): String = if (third == 0) "$first.$second" else "$first.$second.$third"

    companion object {
        fun parse(written: String): Release {
            val numbers = written.split('.').map { it.toIntOrNull() ?: error("`$written` is not a release.") }
            require(numbers.size in 2..3) { "`$written` is not a release." }
            return Release(numbers[0], numbers[1], numbers.getOrElse(2) { 0 })
        }
    }
}

/** The releases from [since] on, up to but not including [before]. A missing end has no limit. */
data class Span(
    val since: Release? = null,
    val before: Release? = null,
) {
    val isAlways: Boolean get() = since == null && before == null

    operator fun contains(release: Release): Boolean = (since == null || release >= since) && (before == null || release < before)
}
