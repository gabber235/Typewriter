package com.typewritermc.formula.stdlib

import com.typewritermc.expression.operations.PortableTextKernel
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider

/**
 * Text functions. Lengths and positions count code points through the portable text kernel, so a creator gets the
 * same answer in formulas and in rules; Kotlin's own members count UTF-16 units, so each function has another Kotlin
 * name.
 */
@TypewriterFormulaProvider
object TextFormulas {
    /** How many characters the text has. */
    @TypewriterFormulaName("length")
    val String.codePointLength: Int get() = PortableTextKernel.length(this)

    /**
     * The characters from [start] up to [end]; fails when the range is outside the text.
     *
     * A character is one code point here, and a position counts them.
     */
    @TypewriterFormulaName("substring")
    fun String.codePointSubstring(
        start: Int,
        end: Int,
    ): String = PortableTextKernel.substring(this, start, end)

    /**
     * The position of the first [needle] at or after [from], or -1.
     *
     * The position counts code points.
     */
    @TypewriterFormulaName("indexOf")
    fun String.codePointIndexOf(
        needle: String,
        from: Int = 0,
    ): Int = PortableTextKernel.indexOf(this, needle, from)

    /** Whether [needle] occurs anywhere in this text. */
    @TypewriterFormulaName("contains")
    fun String.holds(needle: String): Boolean = PortableTextKernel.indexOf(this, needle, 0) >= 0

    @TypewriterFormulaName("plus")
    fun String.concat(other: String): String = this + other

    /** The text in small letters. */
    @TypewriterFormulaName("lowercase")
    fun String.lower(): String = PortableTextKernel.lower(this)

    /** The text in capitals. */
    @TypewriterFormulaName("uppercase")
    fun String.upper(): String = PortableTextKernel.upper(this)

    @TypewriterFormulaName("compareTo")
    fun String.compare(other: String): Int = compareTo(other)

    /** The text a string template builds: its literal parts and interpolated holes, in order. */
    fun template(parts: List<String>): String = parts.joinToString("")
}
