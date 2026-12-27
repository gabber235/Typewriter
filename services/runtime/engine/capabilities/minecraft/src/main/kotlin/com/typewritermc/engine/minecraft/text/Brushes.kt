package com.typewritermc.engine.minecraft.text

import kotlin.math.ceil
import kotlin.math.floor

// How the tags that colour text letter by letter choose their colours, exactly as Adventure does.

/** Gives the characters of a text their colours, one after another. */
internal interface Brush {
    fun colour(): Int

    /** Goes on to the next character. */
    fun advance() = Unit
}

internal data class Solid(
    private val colour: Int,
) : Brush {
    override fun colour() = colour
}

private class Gradient(
    private val scale: ColourScale,
    length: Int,
) : Brush {
    private val step = if (length == 1) 0.0 else scale.span / (length - 1)
    private var index = 0

    override fun colour() = scale.at(index * step + scale.phase * scale.span)

    override fun advance() {
        index++
    }
}

private class Rainbow(
    private val backwards: Boolean,
    private val phase: Double,
    length: Int,
) : Brush {
    private val length = length.coerceAtLeast(1)
    private var index = if (backwards) this.length - 1 else 0

    override fun colour() = hue(((index.toFloat() / length + phase) % 1).toFloat())

    override fun advance() {
        index =
            when {
                !backwards -> index + 1
                index == 0 -> length - 1
                else -> index - 1
            }
    }
}

/** Colours at equal distances, the first at 0, with where a tag starts among them. */
private class ColourScale(
    private val colours: List<Int>,
    val phase: Double,
) {
    val span: Double = colours.lastIndex.toDouble()

    fun at(position: Double): Int {
        val low = floor(position).toInt()
        val high = ceil(position).toInt()
        return mixed(position.toFloat() - low, colours[low.mod(colours.size)], colours[high.mod(colours.size)])
    }
}

internal fun gradient(arguments: List<String>): TagEffect? =
    scaleOf(arguments)?.let { scale -> TagEffect.Paint { length -> Gradient(scale, length) } }

/** One colour for the whole text, between those of the scale. */
internal fun transition(arguments: List<String>): TagEffect? =
    scaleOf(arguments)?.let { scale -> TagEffect.Style { it.copy(brush = Solid(scale.at(scale.phase * scale.span))) } }

internal fun rainbow(arguments: List<String>): TagEffect? {
    val written = arguments.firstOrNull().orEmpty()
    val phase = written.removePrefix("!").ifEmpty { "0" }.toIntOrNull() ?: return null
    return TagEffect.Paint { length -> Rainbow(written.startsWith("!"), phase / RAINBOW_PHASES, length) }
}

/** The colours in [arguments], of which the last can be a phase instead. A phase below 0 runs the other way. */
private fun scaleOf(arguments: List<String>): ColourScale? {
    val phase = arguments.lastOrNull()?.takeIf { colourOf(it) == null }?.let { it.toDoubleOrNull() ?: return null }
    val colours = arguments.dropLast(if (phase == null) 0 else 1).map { colourOf(it) ?: return null }
    val start = phase ?: 0.0
    if (colours.size == 1 || start !in -1.0..1.0) return null
    val scale = colours.ifEmpty { listOf(WHITE, BLACK) }
    return if (start < 0) ColourScale(scale.reversed(), 1 + start) else ColourScale(scale, start)
}

private fun mixed(
    part: Float,
    from: Int,
    to: Int,
): Int {
    val clamped = part.coerceIn(0f, 1f)

    fun channel(shift: Int): Int {
        val start = from shr shift and CHANNEL
        val end = to shr shift and CHANNEL
        return Math.round(start + clamped * (end - start)) shl shift
    }
    return channel(RED_SHIFT) or channel(GREEN_SHIFT) or channel(0)
}

/** The brightest colour of [hue], which runs from 0 to 1 around the colour circle. */
private fun hue(hue: Float): Int {
    val turn = hue * SECTORS
    val sector = floor(turn).toInt()
    val rising = turn - sector
    val falling = 1f - rising
    val (red, green, blue) =
        when (sector) {
            0 -> Triple(1f, 1f - falling, 0f)
            1 -> Triple(falling, 1f, 0f)
            2 -> Triple(0f, 1f, 1f - falling)
            3 -> Triple(0f, falling, 1f)
            4 -> Triple(1f - falling, 0f, 1f)
            else -> Triple(1f, 0f, falling)
        }

    fun channel(value: Float) = (value * CHANNEL).toInt()
    return (channel(red) shl RED_SHIFT) or (channel(green) shl GREEN_SHIFT) or channel(blue)
}

internal const val WHITE = 0xFFFFFF
internal const val RGB = 0xFFFFFF
private const val BLACK = 0x000000
private const val CHANNEL = 0xFF
private const val RED_SHIFT = 16
private const val GREEN_SHIFT = 8
private const val SECTORS = 6
private const val RAINBOW_PHASES = 10.0
